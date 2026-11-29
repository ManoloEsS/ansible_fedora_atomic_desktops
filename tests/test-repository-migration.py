#!/usr/bin/env python3
"""Test repository convergence without writing to system repositories."""

from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "scripts/install-packages.sh").read_text()
FUNCTION = SOURCE[SOURCE.index("install_repo_file() {"):SOURCE.index("\ndownload_repo_file() {")]


class RepositoryMigrationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.expected = self.root / "expected"
        self.legacy = self.root / "legacy"
        self.destination = self.root / "managed.repo"
        self.expected.write_text("Fedora 45\n")
        self.legacy.write_text("Fedora 44\n")

    def converge(self):
        program = """
set -e
info() { :; }
warn() { printf '%s\\n' "$*" >&2; }
die() { printf '%s\\n' "$*" >&2; exit 1; }
is_dry_run() { return 1; }
run_root() {
  case "$1" in
    cp) cp "${@:2}" ;;
    mv) mv "${@:2}" ;;
    install) cp "$8" "$9" ;;
    *) return 1 ;;
  esac
}
""" + FUNCTION + """
install_repo_file "$1" "$2" test "$3"
"""
        return subprocess.run(
            ["bash", "-c", program, "test", str(self.expected), str(self.destination), str(self.legacy)],
            text=True, capture_output=True,
        )

    def test_known_legacy_is_backed_up_and_replaced(self):
        self.destination.write_text("Fedora 44\n")
        result = self.converge()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.destination.read_text(), "Fedora 45\n")
        backups = list(self.root.glob("managed.repo.backup-*"))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_text(), "Fedora 44\n")

    def test_unrecognized_config_is_preserved(self):
        self.destination.write_text("custom settings\n")
        result = self.converge()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.destination.read_text(), "custom settings\n")

    def test_identical_config_is_left_alone(self):
        self.destination.write_text("Fedora 45\n")
        result = self.converge()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(list(self.root.glob("managed.repo.backup-*")), [])

    def test_missing_config_is_installed(self):
        result = self.converge()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.destination.read_text(), "Fedora 45\n")

    def test_symlink_is_not_overwritten(self):
        target = self.root / "custom"
        target.write_text("Fedora 44\n")
        self.destination.symlink_to(target)
        result = self.converge()
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue(self.destination.is_symlink())
        self.assertEqual(target.read_text(), "Fedora 44\n")

    def retire_duplicate(self):
        program = """
set -e
info() { :; }
warn() { :; }
die() { exit 1; }
is_dry_run() { return 1; }
run_root() { "$@"; }
""" + FUNCTION + """
retire_duplicate_repo "$1" "$2"
"""
        return subprocess.run(
            ["bash", "-c", program, "test", str(self.destination), str(self.legacy)],
            text=True, capture_output=True,
        )

    def test_exact_duplicate_is_preserved_as_backup(self):
        self.destination.write_text("Fedora 44\n")
        result = self.retire_duplicate()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(self.destination.exists())
        backups = list(self.root.glob("managed.repo.backup-*"))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_text(), "Fedora 44\n")

    def test_modified_duplicate_is_left_alone(self):
        self.destination.write_text("custom settings\n")
        result = self.retire_duplicate()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.destination.read_text(), "custom settings\n")


if __name__ == "__main__":
    unittest.main()
