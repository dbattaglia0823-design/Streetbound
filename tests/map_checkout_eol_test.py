"""Prove a Windows-style Git checkout preserves every committed map byte.

Publication identity is a SHA-256 of the raw source/archive, not a parsed
JSON value. Simulate core.autocrlf=true even on Linux without touching the
working tree or any user map; compare freshly checked-out files to the
exact index blobs, then validate both bundled maps.
"""
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PATHS = (
    "worlds/published/*.world.json",
    "worlds/*.json",
    "map-editor/maps/*.world.json",
)


def git(*args, inputs=None):
    return subprocess.check_output(
        ["git", "-C", str(ROOT), *args], input=inputs
    )


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    raw_paths = git("ls-files", "-z", "--", *PATHS)
    paths = [p.decode("utf-8") for p in raw_paths.split(b"\0") if p]
    assert paths and len(set(paths)) == len(paths)
    # The rule must protect new files as well as the current catalog.
    future = [
        "worlds/published/world-00000000000000000000.world.json",
        "worlds/published/source-00000000000000000000.world.json",
        "map-editor/maps/future-map.world.json",
    ]
    for path in future:
        attr = git("check-attr", "-z", "text", "--", path).split(b"\0")
        assert attr[2] == b"unset", (path, attr)
    attr = git("check-attr", "-z", "eol", "--", "worlds/future-map.json").split(b"\0")
    assert attr[2] == b"lf", attr

    with tempfile.TemporaryDirectory(prefix="streetbound-map-checkout-") as folder:
        checkout = Path(folder)
        # checkout-index uses the same Git attribute/content filter as
        # checkout, including autocrlf, and has no effect on the real files.
        git("-c", "core.autocrlf=true", "checkout-index", "--force",
            "--ignore-skip-worktree-bits",
            "--prefix=" + checkout.as_posix() + "/", "--stdin", "-z",
            inputs=raw_paths)
        for path in paths:
            expected = git("show", ":" + path)
            actual = (checkout / path).read_bytes()
            assert actual == expected, "Git checkout altered map bytes: " + path

        catalog = json.loads((checkout / "worlds/map-catalog.json").read_bytes())
        names = set()
        for uri in catalog["maps"]:
            entry = json.loads((checkout / uri.removeprefix("res://")).read_bytes())
            archive = checkout / entry["archive"].removeprefix("res://")
            source = checkout / entry["source"].removeprefix("res://")
            assert digest(archive).startswith(archive.name[6:26]), archive
            assert digest(source) == entry["source_sha256"], source
            names.add(entry["name"])
        assert {"Testing Map", "Haven Reach"} <= names, names
        assert json.loads((checkout / "worlds/active-world.json").read_bytes())["name"] == "Testing Map"
    print(f"MAP CHECKOUT BYTE IDENTITY: PASS ({len(paths)} files; both bundled maps; autocrlf=true)")


if __name__ == "__main__":
    main()
