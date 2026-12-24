"""Exercise the public examples with the same isolated Python CLI used by SKILL."""
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEMO = ROOT / "examples" / "ProbeDemo.dspf"


class ImportExamples(unittest.TestCase):
    def run_helper(self, mode, path, valid=True):
        result = subprocess.run(
            [sys.executable, "-I", str(ROOT / "gfParasitics.py"), mode, str(path)],
            encoding="utf-8", stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=False,
        )
        self.assertEqual(result.returncode, 0 if valid else 1, result.stderr or result.stdout)
        lines = result.stdout.splitlines()
        if valid:
            self.assertEqual(lines[-1], "DONE")
            return [line.split("\t") for line in lines[:-1]]
        self.assertEqual(len(lines), 1)
        self.assertTrue(lines[0].startswith("ERROR\t"))

    def test_out_summary(self):
        rows = self.run_helper("dspf", DEMO)
        self.assertEqual(rows[0], ["D", "ProbeDemo", "3", "16", "0", "0"])
        nets = {row[1]: row[2:] for row in rows if row[0] == "N"}
        self.assertEqual(len(nets), 8)
        self.assertEqual(nets["OUT"][:7], ["16.5", "6.5", "10", "4.8", "3", "INP", "3.75"])

    def test_coupling_order_and_symmetry(self):
        pairs = [r[1:] for r in self.run_helper("dspf", DEMO) if r[0] == "P"]
        out = [r for r in pairs if r[0] == "OUT"]
        self.assertEqual(out[0], ["OUT", "INP", "3.75", "2"])
        self.assertEqual(len(out), 7)
        values = [float(r[2]) for r in out]
        self.assertEqual(values, sorted(values, reverse=True))
        self.assertAlmostEqual(sum(values), 10.0)
        for a, b, cc, count in pairs:
            self.assertIn([b, a, cc, count], pairs)

    def test_full_reverse_index_is_not_the_preview(self):
        lines = ["*|DSPF 1.5", ".subckt DEMO A", "*|NET A 1f"]
        lines.extend("*|S (A:{} {} 4)".format(i, i) for i in range(100))
        lines += ["*|S (A:100 0 4)", "*|S (A:101)", ".ends"]
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "many.dspf"
            path.write_text("\n".join(lines) + "\n", encoding="utf-8")
            rows = self.run_helper("dspf", path)
        preview = [v for r in rows if r[0] == "X" for v in r[2:]]
        lookup = [v for r in rows if r[:3] == ["K", "A", "-"] for v in r[3:]]
        self.assertEqual(len(preview), 128)
        self.assertEqual(len(lookup), 200)
        self.assertIn("99", lookup)

    def test_reverse_layers_and_terminals(self):
        lines = ["*|DSPF 1.5", ".subckt DEMO A", "*|NET A 1f",
                 "*|P (A O 0.0 -1 0)", "*|I (I0:D I0 D B 0.0 4.5 8)",
                 "*|S (A:1 9 7 LAYER=M2)", "*|S (A:2 9 7 $LAYER=M1)",
                 "*|S (A:3)", ".ends"]
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "layers.dspf"
            path.write_text("\n".join(lines) + "\n", encoding="utf-8")
            rows = self.run_helper("dspf", path)
        tags = {r[2]: r[3:] for r in rows if r[0] == "K"}
        self.assertEqual(tags, {"-": ["-1", "0", "4.5", "8"],
                                "M2": ["9", "7"], "M1": ["9", "7"]})

    def test_layer_stack(self):
        example = ROOT / "LayerStack_example.csv"
        header = (ROOT / "LayerStack.csv").read_text(encoding="utf-8").splitlines()
        self.assertEqual(header, example.read_text(encoding="utf-8").splitlines()[:1])
        rows = {r[1]: r[2:] for r in self.run_helper("stack", example)}
        self.assertEqual(rows["Route1"][:4], ["Metal1|M1", "0.08", "0.5", "Plane"])
        self.assertEqual(rows["Top"][-2:], ["0.012", "0.024"])

    def test_reject_headerless_and_incomplete_dspf(self):
        lines = DEMO.read_text(encoding="utf-8").splitlines()
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "invalid example.dspf"
            for fragment in (lines[1:], lines[:-1]):
                path.write_text("\n".join(fragment) + "\n", encoding="utf-8")
                self.run_helper("dspf", path, valid=False)


if __name__ == "__main__":
    unittest.main()
