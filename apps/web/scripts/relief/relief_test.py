"""python relief_test.py: the queue and the packed map's format, with made-up files (no game data, no Blender)."""
import io, json, os, sys, tempfile, unittest
from pathlib import Path
from PIL import Image
import relief, webpack


def read_varints(b):
    out, v, s = [], 0, 0
    for c in b:
        v |= (c & 127) << s; s += 7
        if c < 128:
            out.append(v); v = s = 0
    return out


class Queueing(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory(); self.root = Path(self.dir.name); self.q = relief.Queue(self.root)
    def tearDown(self):
        self.dir.cleanup()

    def test_order(self):
        a, b = self.q.add(kind="join", blocks=[]), self.q.add(kind="water"); c = self.q.add(True, kind="block", blocks=["1,2"])
        self.assertEqual([self.q.take()["id"] for _ in range(1)], [c["id"]])
        self.assertEqual(self.q.take()["id"], c["id"], "one left running is taken again")
        self.q.mark(c["id"], state="done", took=5)
        self.assertEqual(self.q.take()["id"], a["id"]); self.q.mark(a["id"], state="failed", took=1)
        self.assertEqual(self.q.take()["id"], b["id"]); self.q.mark(b["id"], state="done", took=1)
        self.assertIsNone(self.q.take())

    def test_first_waits_for_the_running_one(self):
        a = self.q.add(kind="water"); self.q.take(); b = self.q.add(kind="pack"); c = self.q.add(True, kind="join", blocks=[])
        self.assertEqual([j["id"] for j in self.q.read()["jobs"]], [a["id"], c["id"], b["id"]])

    def test_twice_is_once(self):
        a = self.q.add(kind="block", blocks=["1,2"]); self.assertEqual(self.q.add(kind="block", blocks=["1,2"])["id"], a["id"])
        self.assertNotEqual(self.q.add(kind="block", blocks=["1,3"])["id"], a["id"])

    def test_out_of_date_only_near_a_changed_note(self):
        s = dict(root=self.root); (self.root / "notes").mkdir(); p = self.root / "notes" / "forest.json"
        spot = dict(note=1, x=16.0, y=23.0, r=0.1); p.write_text(json.dumps([spot])); near, far = relief.made_from(s, "15,22"), relief.made_from(s, "59,30")
        p.write_text(json.dumps([dict(spot, x=16.1)]))
        self.assertNotEqual(near, relief.made_from(s, "15,22")); self.assertEqual(far, relief.made_from(s, "59,30"))

    def test_steps(self):
        s = dict(root=self.root, map=self.root / "map", export=self.root)
        self.assertEqual(len(relief.steps(s, dict(kind="city", name="x", trial=True))), 1)
        self.assertIn("--try", relief.steps(s, dict(kind="city", name="x", trial=True))[0])
        self.assertNotIn("--try", relief.steps(s, dict(kind="city", name="x"))[0])
        self.assertEqual(relief.steps(s, dict(kind="join", blocks=["1,2"]))[0][-2:], ["1,2", "--relay"])


class Packing(unittest.TestCase):
    def test_ids(self):          # the first of the format's own examples
        self.assertEqual([webpack.tile_id(*t) for t in ((0, 0, 0), (1, 0, 0), (1, 0, 1), (1, 1, 1), (1, 1, 0), (2, 0, 0))], [0, 1, 2, 3, 4, 5])
        for z in range(5):
            ids = sorted(webpack.tile_id(z, x, y) for x in range(1 << z) for y in range(1 << z)); self.assertEqual(ids, list(range(ids[0], ids[0] + 4 ** z)))

    def test_directory(self):
        import gzip
        b = read_varints(gzip.decompress(webpack.directory([(3, 1, 10, 0), (4, 1, 20, 10), (9, 1, 10, 0)])))
        self.assertEqual(b, [3, 3, 1, 5, 1, 1, 1, 10, 20, 10, 1, 0, 1])


if __name__ == "__main__":
    unittest.main()
