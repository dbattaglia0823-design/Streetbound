"""Bound the native editor's isolated publication subprocess.

The publisher commits the active pointer atomically and only after validating
both immutable files. A timeout is an unconfirmed result, never a promise
that the pointer did not change.
"""
import pathlib
import subprocess
import sys

TIMEOUT_SECONDS = 300


def main():
    arguments = sys.argv[1:]
    test_drive = bool(arguments and arguments[0] == "--test-drive")
    target = pathlib.Path(__file__).with_name(
        "build_custom_test_world.py" if test_drive else "publish_custom_world.py")
    if test_drive:
        arguments = arguments[1:]
    try:
        result = subprocess.run([sys.executable, str(target), *arguments],
                                timeout=TIMEOUT_SECONDS)
    except subprocess.TimeoutExpired:
        print("Test Drive preparation timed out after five minutes. Your saved draft was retained." if test_drive else
              "Map publication timed out after five minutes. Inspect the current PLAY selection before retrying; the saved draft was retained.", file=sys.stderr)
        return 124
    return result.returncode


if __name__ == "__main__":
    sys.exit(main())
