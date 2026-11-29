#!/usr/bin/env python3
"""Test greetd command preparation without touching system configuration."""

from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "scripts/configure-greeter.sh").read_text()
START = 'python3 - "$greetd_config" "$updated_greetd" "$wrapper" <<\'PY\'\n'
CODE = SOURCE.split(START, 1)[1].split("\nPY\n", 1)[0]
WRAPPER = "/usr/bin/noctalia-greeter-session"


class GreeterPreparationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.source = self.root / "source.toml"
        self.output = self.root / "output.toml"

    def prepare(self, config):
        self.source.write_text(config)
        return subprocess.run(
            ["python3", "-c", CODE, str(self.source), str(self.output), WRAPPER],
            text=True, capture_output=True,
        )

    def test_known_default_is_updated_without_changing_other_values(self):
        config = '[terminal]\nvt = 1\n\n[default_session]\ncommand = "agreety --cmd /bin/sh"\nuser = "greetd"\n'
        result = self.prepare(config)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            self.output.read_text(),
            config.replace('agreety --cmd /bin/sh', WRAPPER),
        )

    def test_already_configured_is_unchanged(self):
        config = f'[default_session]\ncommand = "{WRAPPER}"\nuser = "greetd"\n'
        result = self.prepare(config)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.output.read_text(), config)

    def test_custom_command_is_not_overwritten(self):
        result = self.prepare('[default_session]\ncommand = "custom-greeter"\nuser = "greetd"\n')
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(self.output.exists())

    def test_invalid_config_is_rejected(self):
        result = self.prepare("[default_session\n")
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(self.output.exists())


if __name__ == "__main__":
    unittest.main()
