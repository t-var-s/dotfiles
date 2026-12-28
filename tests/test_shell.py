"""Load the shell definitions in the real shells, isolated from this user.

Uses only Python's standard library. HOME changes only in child processes.
Set BASH_BINARY or ZSH_BINARY to check another existing build of that shell.
"""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
DEFINITIONS = ROOT / ".shellrc"
# Startup flags that skip this user's own files, and a probe for the section
# that belongs to each shell. Running the other shell's section would print a
# "command not found" error, which the empty-stderr assertion catches.
SHELLS = {
    "bash": (["--noprofile", "--norc"], "shopt -q nocaseglob && echo bash-section"),
    "zsh": (["-f"], "[[ -o autocd ]] && echo zsh-section"),
}


class ShellDefinitionTests(unittest.TestCase):
    def run_shell(self, name, arguments):
        binary = os.environ.get(name.upper() + "_BINARY") or shutil.which(name)
        if not binary:
            self.skipTest(name + " is not installed")
        with tempfile.TemporaryDirectory(prefix="codex-dotfiles-shell.") as home:
            return subprocess.run([binary, *SHELLS[name][0], *arguments],
                                  env={"HOME": home, "PATH": os.environ["PATH"], "TERM": "dumb"},
                                  capture_output=True, text=True, timeout=20, stdin=subprocess.DEVNULL)

    def test_definitions_parse_in_each_shell(self):
        for name in SHELLS:
            with self.subTest(shell=name):
                result = self.run_shell(name, ["-n", str(DEFINITIONS)])
                self.assertEqual((result.returncode, result.stderr), (0, ""))

    def test_definitions_load_quietly_with_their_own_section(self):
        editor = "vim" if shutil.which("vim") else ""
        for name, (_flags, probe) in SHELLS.items():
            with self.subTest(shell=name):
                # Strict modes and a second load must not produce errors either.
                script = 'set -eu; . "$1"; . "$1"; ' + probe + '; echo "${EDITOR:-}"'
                result = self.run_shell(name, ["-c", script, name, str(DEFINITIONS)])
                self.assertEqual((result.returncode, result.stderr), (0, ""))
                self.assertEqual(result.stdout.splitlines(), [name + "-section", editor])


if __name__ == "__main__":
    unittest.main(verbosity=2)
