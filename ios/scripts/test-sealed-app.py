#!/usr/bin/env python3

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent / "sealed-app.py"
# Answers `gh api <path>` from answers.json, by the path without its query.
GH = """#!/usr/bin/env python3
import json, os, sys
print(json.dumps(json.load(open(os.environ["ANSWERS"]))[sys.argv[2].split("?")[0]]))
"""


class SealedApp(unittest.TestCase):
    def setUp(self):
        self.folder = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.folder)
        self.repo = self.folder / "repo"
        self.repo.mkdir()
        shutil.copy(SCRIPT, self.repo)
        (self.folder / "gh").write_text(GH)
        (self.folder / "gh").chmod(0o755)
        self.env = {
            "PATH": f"{self.folder}:{os.environ['PATH']}", "HOME": str(self.folder), "ANSWERS": str(self.folder / "answers.json"),
            "GITHUB_REPOSITORY": "o/r", "XCODE_SDK_DEPLOY_KEY": "the key",
        }
        self.git("init", "-q")
        self.commit("one")
        self.app = self.folder / "HEX.app"
        (self.app / "PlugIns").mkdir(parents=True)
        (self.app / "HEX").write_bytes(b"binary")
        (self.app / "HEX").chmod(0o755)
        self.sealed = self.folder / "sealed"

    def git(self, *args):
        subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.com", *args], cwd=self.repo, env=self.env, check=True)

    def commit(self, content):
        (self.repo / "file").write_text(content)
        self.git("add", "file")
        self.git("commit", "-q", "--allow-empty", "-m", "x")

    def run_script(self, *args, **env):
        return subprocess.run(
            [sys.executable, str(self.repo / SCRIPT.name), *map(str, args)], capture_output=True, text=True, env=self.env | env,
        )

    def open(self, kind="device", **env):
        return self.run_script("open", kind, self.sealed, self.folder / "out", **env)

    def seal(self):
        result = self.run_script("seal", "device", self.app, self.sealed)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_the_app_comes_back_as_it_was(self):
        self.seal()
        self.assertNotIn(b"binary", self.sealed.read_bytes())
        self.commit("one") # The same files in another commit, as after a merge.
        result = self.open()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.folder / "out/HEX.app/HEX").read_bytes(), b"binary")
        self.assertTrue(os.access(self.folder / "out/HEX.app/HEX", os.X_OK))
        self.assertTrue((self.folder / "out/HEX.app/PlugIns").is_dir())

    def test_another_key_kind_other_files_or_a_changed_app_dont_open(self):
        self.seal()
        self.assertEqual(self.open(XCODE_SDK_DEPLOY_KEY="another").returncode, 1)
        self.assertEqual(self.open(XCODE_SDK_DEPLOY_KEY="").returncode, 1)
        self.assertEqual(self.open("simulator").returncode, 1)
        self.commit("two")
        self.assertIn("isn't the app built from these files", self.open().stderr)
        self.commit("one")
        data = bytearray(self.sealed.read_bytes())
        data[-1] ^= 1
        self.sealed.write_bytes(data)
        self.assertEqual(self.open().returncode, 1)
        self.assertFalse((self.folder / "out").exists())

    def find(self, *runs):
        """Each run: its conclusion, and what is unusual about it."""
        answers = {"repos/o/r/actions/artifacts": {"artifacts": []}}
        for number, (conclusion, odd) in enumerate(runs, 1):
            answers["repos/o/r/actions/artifacts"]["artifacts"].append({
                "expired": odd.get("expired", False),
                "workflow_run": {"id": number, "repository_id": 7, "head_repository_id": odd.get("head", 7)},
            })
            answers[f"repos/o/r/actions/runs/{number}"] = {
                "id": number, "conclusion": conclusion, "event": odd.get("event", "pull_request"),
                "path": odd.get("path", ".github/workflows/ios.yml"),
            }
        (self.folder / "answers.json").write_text(json.dumps(answers))
        result = self.run_script("find", "device")
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout.split()

    def test_finds_the_run_that_passed_before_any_other(self):
        self.assertEqual(self.find(("success", {})), ["run=1", "tested=true"])
        self.assertEqual(self.find(("failure", {}), (None, {}), ("success", {})), ["run=3", "tested=true"])

    def test_an_app_whose_run_didnt_pass_is_untested(self):
        self.assertEqual(self.find((None, {}), ("failure", {})), ["run=1", "tested=false"])

    def test_only_this_repositorys_pull_requests_count(self):
        self.assertEqual(self.find(), [])
        self.assertEqual(self.find(
            ("success", {"head": 8}), ("success", {"event": "push"}), ("success", {"expired": True}),
            ("success", {"path": ".github/workflows/other.yml"}),
        ), [])

    def wait(self, artifacts, status):
        run = "repos/o/r/actions/runs/5"
        (self.folder / "answers.json").write_text(json.dumps({
            f"{run}/artifacts": {"artifacts": artifacts},
            f"{run}/attempts/2/jobs": {"jobs": [{"name": "other", "status": "completed"}, {"name": "builds", "status": status}]},
        }))
        return self.run_script("wait", "simulator", "builds", GITHUB_RUN_ID="5", GITHUB_RUN_ATTEMPT="2")

    def test_waiting_ends_with_the_app_or_with_the_job_that_builds_it(self):
        self.assertEqual(self.wait([{"expired": False}], "in_progress").returncode, 0)
        self.assertEqual(self.wait([{"expired": False}], "completed").returncode, 0)
        for artifacts in [], [{"expired": True}]:
            self.assertIn("the job builds ended", self.wait(artifacts, "completed").stderr)


if __name__ == "__main__":
    unittest.main()
