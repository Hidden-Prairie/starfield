import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "priv" / "starfield_generate.py"
SPEC = importlib.util.spec_from_file_location("starfield_generate", SCRIPT)
CODEGEN = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = CODEGEN
SPEC.loader.exec_module(CODEGEN)


def field(name, algebraic_type):
    return {"name": {"some": name}, "algebraic_type": algebraic_type}


def fixture():
    return {
        "typespace": {"types": [
            {"Product": {"elements": [field("type", {"U8": []}), field("Type", {"Bool": []})]}},
        ]},
        "tables": [{"name": "source_log", "product_type_ref": 0}],
        "reducers": [{"name": "emitLog", "params": {"elements": [field("case", {"Ref": 0})]}}],
    }


class GeneratorTests(unittest.TestCase):
    def test_reserved_words_and_collisions_preserve_source_names(self):
        out = CODEGEN.Generator(fixture()).generate()
        self.assertIn("type_2: Int", out)
        self.assertIn("type_3: Bool", out)
        self.assertIn('codec.field(raw, "type",', out)
        self.assertIn('codec.field(raw, "Type",', out)
        self.assertIn('starfield.submit(client, "emitLog",', out)
        self.assertEqual(out, CODEGEN.Generator(fixture()).generate())

    def test_failure_leaves_existing_output_and_neighbor_untouched(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            schema = folder / "schema.json"
            schema.write_text(json.dumps(fixture()))
            output = folder / "src"
            output.mkdir()
            neighbor = output / "user.gleam"
            neighbor.write_text("my file")
            subprocess.run([sys.executable, SCRIPT, schema, output], check=True, capture_output=True)
            bindings = output / "starfield_bindings.gleam"
            first = bindings.read_bytes()
            invalid = fixture()
            invalid["reducers"][0]["params"]["elements"] = [field("value", {"Map": {}})]
            schema.write_text(json.dumps(invalid))
            result = subprocess.run([sys.executable, SCRIPT, schema, output], capture_output=True, text=True)
            self.assertEqual(result.returncode, 1)
            self.assertIn("reducer emitLog.value: unsupported SATS type 'Map'", result.stderr)
            self.assertEqual(first, bindings.read_bytes())
            self.assertEqual(neighbor.read_text(), "my file")

    def test_v10_explicit_names_and_private_reducers(self):
        original = fixture()
        schema = {"sections": [
            {"CaseConversionPolicy": {"None": []}},
            {"Typespace": original["typespace"]},
            {"Tables": [{"source_name": "source_log", "product_type_ref": 0}]},
            {"Reducers": [
                {"source_name": "emitLog", "visibility": {"ClientCallable": []},
                 "params": original["reducers"][0]["params"]},
                {"source_name": "housekeeping", "visibility": {"Private": []},
                 "params": {"elements": []}},
            ]},
            {"ExplicitNames": {"entries": [
                {"Table": {"source_name": "source_log", "canonical_name": "public_log"}},
                {"Function": {"source_name": "emitLog", "canonical_name": "write_log"}},
            ]}},
        ]}
        out = CODEGEN.Generator(schema).generate()
        self.assertIn('starfield.rows(view, "public_log",', out)
        self.assertIn('starfield.submit(client, "write_log",', out)
        self.assertNotIn("housekeeping", out)

    def test_recursion_is_reported(self):
        schema = fixture()
        schema["typespace"]["types"][0]["Product"]["elements"] = [field("next", {"Ref": 0})]
        with self.assertRaisesRegex(CODEGEN.SchemaError, r"table source_log\.next: recursive"):
            CODEGEN.Generator(schema).generate()

    def test_gleam_file_requires_generator_marker(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "starfield_bindings.gleam"
            output.write_text("pub const content = 42")
            with self.assertRaisesRegex(CODEGEN.SchemaError, "did not generate"):
                CODEGEN.write_bindings(CODEGEN.HEADER, Path(directory))
            self.assertEqual(output.read_text(), "pub const content = 42")


if __name__ == "__main__":
    unittest.main()
