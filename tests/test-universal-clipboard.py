#!/usr/bin/env python3
"""Exercise clipboard routing without sending real input or touching the clipboard."""

import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "dotfiles/local-bin/.local/bin/umbriel-universal-clipboard"


class ClipboardRoutingTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.log = self.root / "wtype.log"
        self.executable("umbriel", 'printf "%s" "$WINDOW_JSON"\nexit "${QUERY_STATUS:-0}"\n')
        self.executable("wtype", 'printf "%s\\n" "$@" > "$WTYPE_LOG"\n')
        self.env = os.environ.copy()
        self.env.update(PATH=f"{self.root}:{os.environ['PATH']}", WTYPE_LOG=str(self.log))
        for name in ("NIRI_SOCKET", "UMBRIEL_SOCKET", "XDG_CURRENT_DESKTOP"):
            self.env.pop(name, None)

    def executable(self, name, body):
        path = self.root / name
        path.write_text("#!/usr/bin/env bash\n" + body)
        path.chmod(0o755)

    def run_helper(self, action, app_id, **extra):
        self.env.update(WINDOW_JSON=json.dumps({"app_id": app_id}), **extra)
        return subprocess.run([str(SCRIPT), action], env=self.env, text=True, capture_output=True)

    def test_browser_shortcuts(self):
        for action, key in (("copy", "c"), ("paste", "v"), ("cut", "x")):
            with self.subTest(action=action):
                result = self.run_helper(action, "brave-origin")
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(self.log.read_text().splitlines(), ["-M", "ctrl", "-k", key, "-m", "ctrl"])

    def test_terminal_copy_and_paste(self):
        for action, args in (
            ("copy", ["-M", "ctrl", "-P", "Insert", "-p", "Insert", "-m", "ctrl"]),
            ("paste", ["-M", "shift", "-P", "Insert", "-p", "Insert", "-m", "shift"]),
            ("cut", ["-M", "ctrl", "-P", "x", "-p", "x", "-m", "ctrl"]),
        ):
            with self.subTest(action=action):
                result = self.run_helper(action, "com.mitchellh.ghostty")
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(self.log.read_text().splitlines(), args)

    def test_alacritty_uses_clipboard_shortcuts(self):
        for app_id in ("Alacritty", "alacritty", "org.alacritty.Alacritty"):
            for action, key in (("copy", "c"), ("paste", "v")):
                with self.subTest(app_id=app_id, action=action):
                    result = self.run_helper(action, app_id)
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertEqual(
                        self.log.read_text().splitlines(),
                        ["-M", "ctrl", "-M", "shift", "-k", key, "-m", "shift", "-m", "ctrl"],
                    )

    def test_missing_app_id_does_not_inject(self):
        result = self.run_helper("paste", None)
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(self.log.exists())

    def test_failed_query_does_not_inject(self):
        result = self.run_helper("copy", "firefox", QUERY_STATUS="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(self.log.exists())


if __name__ == "__main__":
    unittest.main()
