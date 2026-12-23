"""Exercise the project wrapper with the pinned gdmutant CLI."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = "compare.gd"
SUITE = "tests/unit/test_compare.gd"


class MutationCLI(unittest.TestCase):
  def setUp(self):
    directory = tempfile.TemporaryDirectory()
    self.addCleanup(directory.cleanup)
    self.project = Path(directory.name)
    self.env = dict(os.environ, XDG_DATA_HOME=str(self.project / "local-data"),
                    GIT_CONFIG_GLOBAL=os.devnull)
    for filename in ("scripts/mutate.py", ".gdmutant.toml", ".gutconfig.json"):
      (self.project / filename).parent.mkdir(exist_ok=True)
      shutil.copy(ROOT / filename, self.project / filename)
    shutil.copytree(ROOT / "addons/gut", self.project / "addons/gut")
    (self.project / ".godot/imported").mkdir(parents=True)
    (self.project / "project.godot").write_text('config_version=5\n[application]\nconfig/name="Probe"\n')
    (self.project / SCRIPT).write_text("extends RefCounted\nstatic func higher(a, b):\n  return a > b\n")
    (self.project / "tests/unit").mkdir(parents=True)
    (self.project / SUITE).write_text(
      'extends GutTest\nfunc test_equal():\n'
      '  FileAccess.open("user://probe", FileAccess.WRITE).close()\n'
      '  FileAccess.open("res://probe", FileAccess.WRITE).close()\n'
      '  assert_false(preload("res://compare.gd").higher(2, 2))\n')

  def mutate(self, *args):
    return subprocess.run(
      [sys.executable, "scripts/mutate.py", SCRIPT, *args],
      cwd=self.project, env=self.env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    )

  def test_preview_generates_boundary_mutations_without_godot(self):
    self.env["PATH"] = ""
    result = self.mutate("--dry-run")
    self.assertEqual(result.returncode, 0, result.stdout)
    self.assertIn("> -> >=", result.stdout)

  def test_only_selected_suite_runs_and_only_report_leaves_sandbox(self):
    (self.project / "tests/unit/test_wrong.gd").write_text(
      'extends GutTest\nfunc test_wrong():\n  fail_test("unselected")\n')
    result = self.mutate("--test", SUITE, "--json", "report.json")
    self.assertEqual(result.returncode, 0, result.stdout)
    report = json.loads((self.project / "report.json").read_text())
    self.assertIn("Killed", [m["status"] for m in report["files"][SCRIPT]["mutants"]])
    self.assertEqual(list(self.project.rglob("probe")), [])

  def test_changed_line_run_includes_only_the_unstaged_edit(self):
    def git(*args):
      subprocess.run(["git", *args], cwd=self.project, env=self.env, check=True)

    git("init", "-q")
    git("add", SCRIPT)
    git("-c", "user.name=Test", "-c", "user.email=test@example.org", "commit", "-qm", "baseline")
    with (self.project / SCRIPT).open("a") as source:
      source.write("static func lower(a, b):\n  return a < b\n")
    # Git hooks may pass their own index. The sandbox must never write to it.
    index = self.project / "hook-index"
    self.env["GIT_INDEX_FILE"] = str(index)
    result = self.mutate("--test", SUITE, "--since", "HEAD", "--json", "changed.json")
    self.assertEqual(result.returncode, 0, result.stdout)
    self.assertFalse(index.exists())
    report = json.loads((self.project / "changed.json").read_text())
    mutations = report["files"][SCRIPT]["mutants"]
    self.assertEqual({m["location"]["start"]["line"] for m in mutations}, {5})
    self.assertIn("Survived", [m["status"] for m in mutations])


if __name__ == "__main__":
  unittest.main()
