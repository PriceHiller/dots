#!/usr/bin/env -S nix shell nixpkgs#python3 nixpkgs#nix-prefetch-git --command python3

import argparse
import ast
import hashlib
import io
import json
import re
import subprocess
import sys
import tarfile
import tempfile
import tomllib
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from http.client import HTTPResponse
from pathlib import Path
from typing import TypedDict, cast

SOURCES = Path(__file__).with_name("sources.json")
COMMIT = re.compile(r"[0-9a-f]{40}")


class Arguments(argparse.Namespace):
    ref: str = "main"


class Pin(TypedDict):
    rev: str
    hash: str


class External(Pin):
    url: str


class Sources(TypedDict):
    version: str
    neovide: Pin
    skia: Pin
    externals: dict[str, External]


def download(url: str) -> bytes:
    with cast(HTTPResponse, urllib.request.urlopen(url, timeout=60)) as response:
        return response.read()


def text(value: object, field: str) -> str:
    if not isinstance(value, str) or value == "":
        raise ValueError(f"Expected a non-empty string for {field}")
    return value


def json_fields(data: bytes) -> dict[str, object]:
    return cast(dict[str, object], json.loads(data))


def resolve(repo: str, ref: str) -> str:
    if COMMIT.fullmatch(ref) is not None:
        return ref
    print(f"Resolving {repo}@{ref}...")
    url = f"https://api.github.com/repos/{repo}/commits/{urllib.parse.quote(ref, safe='')}"
    return text(json_fields(download(url))["sha"], "GitHub commit SHA")


def prefetch(repo: str, rev: str) -> tuple[Pin, Path]:
    print(f"Fetching {repo}@{rev}...")
    url = f"https://github.com/{repo}/archive/{rev}.tar.gz"
    result = json_fields(
        subprocess.check_output(
            [
                "nix",
                "store",
                "prefetch-file",
                "--json",
                "--unpack",
                "--name",
                "source",
                url,
            ]
        )
    )
    pin: Pin = {"rev": rev, "hash": text(result["hash"], "source hash")}
    return pin, Path(text(result["storePath"], "store path"))


def skia_ref(source: Path) -> str:
    lock = tomllib.loads((source / "Cargo.lock").read_text())
    packages = cast(list[dict[str, object]], lock["package"])
    bindings = [p for p in packages if p["name"] == "skia-bindings"]
    if len(bindings) != 1 or "checksum" not in bindings[0]:
        raise ValueError("Expected one crates.io skia-bindings entry in Cargo.lock")

    crate = f"skia-bindings-{bindings[0]['version']}"
    print(f"Reading Skia ref from {crate}...")
    data = download(f"https://static.crates.io/crates/skia-bindings/{crate}.crate")
    if hashlib.sha256(data).hexdigest() != bindings[0]["checksum"]:
        raise ValueError(f"{crate} checksum differs from Cargo.lock")
    with tarfile.open(fileobj=io.BytesIO(data)) as archive:
        manifest = archive.extractfile(f"{crate}/Cargo.toml")
        if manifest is None:
            raise ValueError(f"Missing Cargo.toml in {crate}")
        metadata = cast(
            dict[str, object], tomllib.load(manifest)["package"]["metadata"]
        )
        return text(metadata["skia"], "Skia ref")


def external_refs(source: Path) -> dict[str, str]:
    tree = ast.parse((source / "DEPS").read_text())
    prefix = "third_party/externals/"
    for node in tree.body:
        match node:
            case ast.Assign(targets=[ast.Name(id="deps")], value=ast.Dict() as deps):
                refs: dict[str, str] = {}
                for key, value in zip(deps.keys, deps.values):
                    if not isinstance(key, ast.Constant) or not isinstance(
                        key.value, str
                    ):
                        continue
                    if key.value.startswith(prefix):
                        refs[key.value.removeprefix(prefix)] = text(
                            cast(object, ast.literal_eval(value)), key.value
                        )
                if len(refs) > 0:
                    return refs
            case _:
                continue
    raise ValueError("No Skia externals found in DEPS")


def update_externals(source: Path, old: dict[str, External]) -> dict[str, External]:
    def fetch(item: tuple[str, str]) -> tuple[str, External]:
        name, ref = item
        url, rev = ref.rsplit("@", 1)
        if not url.startswith("https://") or COMMIT.fullmatch(rev) is None:
            raise ValueError(f"Unexpected Skia external: {ref}")
        if name in old and old[name]["url"] == url and old[name]["rev"] == rev:
            return name, old[name]
        print(f"Fetching {name}@{rev}...")
        output = subprocess.check_output(["nix-prefetch-git", url, "--rev", rev])
        digest = text(json_fields(output)["hash"], f"{name} hash")
        return name, {"url": url, "rev": rev, "hash": digest}

    with ThreadPoolExecutor(max_workers=4) as executor:
        return dict(executor.map(fetch, external_refs(source).items()))


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Update Neovide and its Skia dependencies."
    )
    _ = parser.add_argument(
        "ref",
        nargs="?",
        default=Arguments.ref,
        help="commit, tag or branch (default: %(default)s)",
    )
    args = parser.parse_args(namespace=Arguments())
    sources = cast(Sources, json.loads(SOURCES.read_text()))
    rev = resolve("neovide/neovide", args.ref)
    if rev == sources["neovide"]["rev"]:
        print(f"Already pinned to {rev}")
        return

    sources["neovide"], source = prefetch("neovide/neovide", rev)
    manifest = tomllib.loads((source / "Cargo.toml").read_text())
    package = cast(dict[str, object], manifest["package"])
    version = text(package["version"], "Neovide version")
    major, minor, _ = version.split(".", 2)
    sources["version"] = f"{major}.{minor}.x"

    skia = resolve("rust-skia/skia", skia_ref(source))
    if skia != sources["skia"]["rev"]:
        sources["skia"], source = prefetch("rust-skia/skia", skia)
        sources["externals"] = update_externals(source, sources["externals"])

    with tempfile.TemporaryDirectory(dir=SOURCES.parent) as tmp:
        path = Path(tmp) / SOURCES.name
        _ = path.write_text(json.dumps(sources, indent=2) + "\n")
        _ = path.replace(SOURCES)
    print(f"Updated Neovide to {rev} (Skia {skia})")


if __name__ == "__main__":
    try:
        main()
    except (
        OSError,
        ValueError,
        KeyError,
        tarfile.TarError,
        subprocess.CalledProcessError,
    ) as error:
        sys.exit(f"Update failed: {error}")
