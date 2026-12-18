"""Run the actual batch launcher on Windows without starting a server."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


@unittest.skipUnless(os.name == "nt", "Requires Windows cmd.exe")
class LauncherTests(unittest.TestCase):
    def launch(self, **settings):
        with tempfile.TemporaryDirectory(prefix="Lever monitor ") as folder:
            env = os.environ.copy()
            env.pop("CONDA_PREFIX", None)
            env.pop("LEVER_PYTHON", None)
            env.update(settings)
            # Simulate a double-click environment without Python on PATH.
            env["PATH"] = os.path.join(env["SystemRoot"], "System32")
            launcher = Path(__file__).resolve().parents[1] / "start_monitor.cmd"
            return subprocess.run(
                [env["COMSPEC"], "/d", "/c", str(launcher), "--demo", "--help"],
                env=env, cwd=folder, input="\n", text=True, capture_output=True, timeout=20,
            )

    def test_active_environment(self):
        result = self.launch(CONDA_PREFIX=str(Path(sys.executable).parent))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("--demo", result.stdout)

    def test_explicit_override(self):
        result = self.launch(LEVER_PYTHON=sys.executable)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("--root", result.stdout)

    def test_missing_override_gives_anaconda_instructions(self):
        result = self.launch(LEVER_PYTHON=r"C:\missing lever environment\python.exe")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Anaconda Prompt", result.stdout)
        self.assertIn("monitor.py", result.stdout)
