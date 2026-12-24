"""Strict cross-platform comparison of immutable compiled world payloads.

Do not normalize archive bytes, round persisted geometry, or weaken content
addressing. A regenerated archive may differ only in finite floating-point
geometry because libm/hypot/interpolation differ by a few ULPs across the
supported macOS and Linux Python builds. Same-platform recompiles must still
produce byte-identical payloads.
"""
import json
import math

ABSOLUTE_FLOAT_TOLERANCE = 1e-9


def assert_archive_equivalent(test, actual_bytes, immutable_bytes):
    """Require exact recursive schema/order/values except tiny finite floats."""
    actual=json.loads(actual_bytes)
    expected=json.loads(immutable_bytes)

    def visit(a,b,path):
        # Python's ordinary equality allows bool/int/float to compare equal;
        # explicitly require types so IDs, flags and serialized representation
        # cannot silently change.
        if type(a) is not type(b):
            test.fail(f"{path}: type {type(a).__name__} != {type(b).__name__}")
        if isinstance(a,dict):
            if list(a)!=list(b):
                test.fail(f"{path}: dictionary keys or order differ")
            for key in a:
                visit(a[key],b[key],f"{path}.{key}")
        elif isinstance(a,list):
            if len(a)!=len(b):
                test.fail(f"{path}: list length {len(a)} != {len(b)}")
            for i,(x,y) in enumerate(zip(a,b)):
                visit(x,y,f"{path}[{i}]")
        elif type(a) is float:
            if not math.isfinite(a) or not math.isfinite(b) or not math.isclose(
                a,b,rel_tol=0.0,abs_tol=ABSOLUTE_FLOAT_TOLERANCE
            ):
                test.fail(f"{path}: finite float {a!r} != {b!r} (abs tolerance {ABSOLUTE_FLOAT_TOLERANCE:g})")
        elif a!=b:
            test.fail(f"{path}: exact value {a!r} != {b!r}")

    visit(actual,expected,"$")


def assert_repeated_compile(test, first, second, immutable_bytes):
    """Local compiler remains deterministic; archived geometry stays exact."""
    test.assertEqual(first["binary"],second["binary"],"same-platform recompiles changed exact bytes")
    test.assertEqual(first["manifest"],second["manifest"],"same-platform content identity changed")
    test.assertEqual(first["raw"],second["raw"],"same-platform source bytes changed")
    assert_archive_equivalent(test,first["binary"],immutable_bytes)
