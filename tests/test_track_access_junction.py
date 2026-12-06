"""Mixed track junctions must not impose street control on the circuit."""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from junction_bake import build_junctions


class TrackAccessTest(unittest.TestCase):
    def test_pit_lane_join(self):
        nodes = {"a": [10, 40], "b": [110, 40], "c": [35, 80], "d": [65, 40]}
        roads = [
            dict(id=0, name="Circuit", kind="track", width=12, lanes=2,
                 surface="ASPHALT", start="a", end="b", points=[nodes["a"], nodes["b"]]),
            dict(id=1, name="Pit lane", kind="local", width=8, lanes=2,
                 surface="ASPHALT", start="c", end="d", points=[nodes["c"], nodes["d"]]),
        ]
        segments = [dict(road=i, a=r["points"][0], b=r["points"][1])
                    for i, r in enumerate(roads)]
        junctions, connections, _ = build_junctions(roads, nodes, segments, {"0,0": [0, 1]})
        self.assertIn((0, 1), connections)
        self.assertEqual(len(junctions), 1)
        junction = junctions[0]
        self.assertTrue(junction["track_access"])
        self.assertGreaterEqual(len(junction["polygon"]), 3)
        for arm in junction["approaches"]:
            self.assertEqual(arm["control"], "none" if arm["road"] == 0 else "yield")
        self.assertTrue(roads[1]["marking_gaps"])


if __name__ == "__main__":
    unittest.main()
