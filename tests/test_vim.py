"""Check vimrc behavior in the real Vim found on the path.

Set VIM_BINARY to test another existing binary, including Vim 7.4.
"""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class VimTests(unittest.TestCase):
    def setUp(self):
        self.binary = os.environ.get("VIM_BINARY") or shutil.which("vim")
        if not self.binary:
            self.skipTest("vim not found")
        self.temporary = tempfile.TemporaryDirectory(prefix="dotfiles-vim-test.")
        self.home = Path(self.temporary.name)
        self.env = {key: value for key, value in os.environ.items() if key not in ("VIMINIT", "EXINIT", "MYVIMRC")}
        self.env["HOME"] = str(self.home)

    def tearDown(self):
        self.temporary.cleanup()

    def tabstop_after_opening(self, vimrc, text):
        opened = self.home / "opened.txt"
        opened.write_text(text)
        result_file = self.home / "tabstop"
        subprocess.run(
            [self.binary, "-N", "-u", vimrc, "-i", "NONE", "-n", "-es",
             "-c", "call writefile([&tabstop], '%s')" % result_file, "-c", "qa!", str(opened)],
            env=self.env, cwd=self.home, capture_output=True, timeout=10,
        )
        return result_file.read_text().strip()

    # tests.yaml: vim-ignores-modelines
    def test_modeline_options_are_ignored(self):
        text = "plain text\n# vim: set tabstop=2:\n"
        self.assertEqual(self.tabstop_after_opening("NONE", text), "2")
        self.assertEqual(self.tabstop_after_opening(str(ROOT / ".vimrc"), text), "4")


if __name__ == "__main__":
    unittest.main()
