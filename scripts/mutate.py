"""Run gdmutant against selected GUT suites in a disposable Godot project."""

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[1]


def prepare_project(project, suites):
  # gdmutant imports the project and edits sources in place in serial mode.
  # Copy even the imports, and dereference links so writes stay in the sandbox.
  shutil.copytree(ROOT, project, dirs_exist_ok=True, ignore=shutil.ignore_patterns(
    ".git", ".godot", ".venv", "artifacts", "test-results.xml", "tests", project.parent.name,
  ))
  shutil.copytree(ROOT / ".godot/imported", project / ".godot/imported")

  # Keep the real test paths for reports. GUT adds configured directories to
  # gdmutant's selection, which would defeat per-file coverage analysis.
  config = project / ".gutconfig.json"
  options = json.loads(config.read_text())
  options.update(dirs=[], tests=[], include_subdirs=True)
  config.write_text(json.dumps(options))
  for suite in suites:
    (project / suite).parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(ROOT / suite, project / suite)


def main():
  # Git hooks export these. The temporary checkout must use its own index.
  for key in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR",
              "GIT_OBJECT_DIRECTORY", "GIT_PREFIX"):
    os.environ.pop(key, None)
  parser = argparse.ArgumentParser(description=__doc__)
  parser.add_argument("scripts", nargs="+", type=Path, help="project-relative GDScript files")
  parser.add_argument("--dry-run", action="store_true", help="list mutations without running Godot")
  parser.add_argument("--test", action="append", type=Path, default=[], help="GUT suite (repeatable)")
  parser.add_argument("--json", type=Path, help="save the JSON report here")
  parser.add_argument("--html", type=Path, help="save the HTML report here")
  parser.add_argument("--since", help="only mutate lines changed since this Git ref")
  parser.add_argument("--shard", help="run one slice of the mutations (k/n)")
  parser.add_argument("--jobs", help="gdmutant workers (default: 1)")
  parser.add_argument("--timeout", type=int, help="seconds per GUT run")
  parser.add_argument("--coverage-analysis", choices=["off", "all", "per-file"])
  args = parser.parse_args()
  for path in args.scripts + args.test:
    if path.is_absolute() or ".." in path.parts or path.suffix != ".gd" or not (ROOT / path).is_file():
      parser.error(f"Expected a project-relative GDScript file: {path}")
  command = [sys.executable, "-m", "gdmutant.cli", "run", *args.scripts]
  for flag in ("shard", "jobs", "timeout", "coverage-analysis"):
    value = getattr(args, flag.replace("-", "_"))
    if value is not None:
      command.extend([f"--{flag}", str(value)])
  if args.since:
    ref = subprocess.run(["git", "rev-parse", "--verify", "--end-of-options", args.since + "^{commit}"],
                         cwd=ROOT, text=True, stdout=subprocess.PIPE)
    if ref.returncode:
      parser.error(f"Unknown Git ref: {args.since}")
    command.extend(["--since", ref.stdout.strip()])
  if args.dry_run:
    return subprocess.call([*command, "--dry-run"], cwd=ROOT)
  if not sys.platform.startswith("linux"):
    parser.error("Save Slot isolation requires Linux")
  if not args.test:
    parser.error("Select a GUT suite with --test")
  for suite in args.test:
    if suite.parts[0] != "tests" or not suite.name.startswith("test_"):
      parser.error(f"Expected a GUT suite under tests/: {suite}")
  if not (ROOT / ".godot/imported").is_dir():
    parser.error("Import the project in Godot first")
  for flag, report in (("--json", args.json), ("--html", args.html)):
    if report:
      command.extend([flag, report.absolute()])
  with tempfile.TemporaryDirectory(prefix="znd-mutants-") as folder:
    project = Path(folder) / "project"
    if args.since:
      # gdmutant diffs inside the copy. Share Git objects but give it its own
      # index and overlay the actual working files, including unstaged edits.
      subprocess.run(["git", "clone", "-q", "--shared", "--no-checkout", ROOT, project], check=True)
      subprocess.run(["git", "read-tree", "HEAD"], cwd=project, check=True)
    prepare_project(project, args.test)
    env = dict(os.environ, XDG_DATA_HOME=str(Path(folder) / "data"), TMPDIR=folder)
    return subprocess.call(command, cwd=project, env=env)


if __name__ == "__main__":
  sys.exit(main())
