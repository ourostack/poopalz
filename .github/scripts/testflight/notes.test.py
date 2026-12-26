#!/usr/bin/env python3
"""python3 .github/scripts/testflight/notes.test.py"""
import os, subprocess, sys, tempfile, unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import notes


class Notes(unittest.TestCase):
    def test_a_plain_note_is_fine(self):
        self.assertEqual(notes.problems("n", "Draw your own poo. After a drop, tap the smiley beside Flush, then the pencil."), [])
        self.assertEqual(notes.problems("n", "Nothing to see.\n"), [])

    def test_commit_titles_are_refused(self):
        for title in ("Update to Ouro UI v1.3.1379 (#223). Look at Me.", "Tidy the API. Nobody will see it.", "It reads better. See https://poopalz.com now.", "Draw one. Tap ✏️.", "Have a 💩. It's on Drop."):
            self.assertTrue(notes.problems("n", title), title)
        self.assertIn("where to find it", notes.problems("n", "Draw your own poo.")[0])

    def test_only_what_people_could_notice_needs_a_note(self):
        self.assertEqual(notes.seen(["project.yml", ".github/ouro-hx-installed.json", "api/src/index.ts", "PoopalzUITests/A.swift",
                                     "Packages/PoopalzCore/Tests/T.swift", "whats-new/a.md"]), [])
        app = ["Poopalz/App/AppModel.swift", "PoopalzWidgets/W.swift", "Packages/PoopalzCore/Sources/PoopalzCore/Badge.swift"]
        self.assertEqual(notes.seen(app), app)

    def test_it_never_goes_over_apples_limit(self):
        self.assertLess(len(notes.compose(["x" * 200] * 40, [])), 4000)

    def test_builds_in_a_real_repository(self):
        with tempfile.TemporaryDirectory() as d:
            def git(*a): return subprocess.run(["git", "-C", d, "-c", "user.name=t", "-c", "user.email=t@example.com", *a], check=True, capture_output=True, text=True).stdout.strip()
            def commit(**files):
                for path, text in files.items():
                    path = os.path.join(d, path.replace("__", "/").replace("_md", ".md")); os.makedirs(os.path.dirname(path), exist_ok=True)
                    with open(path, "w") as f: f.write(text)
                git("add", "-A"); git("commit", "-qm", "x"); return git("rev-parse", "HEAD")
            def run(*a): return subprocess.run([sys.executable, "-I", os.path.join(HERE, "notes.py"), *a], cwd=d, capture_output=True, text=True)
            git("init", "-q"); commit(whats_new_README="x")
            first = commit(**{"whats-new__draw_md": "Draw one. Tap the pencil.", "whats-new__README_md": "How to."})
            self.assertEqual(run("write").stdout, "New to try:\n• Draw one. Tap the pencil.\n")
            quiet = commit(**{"Poopalz__a": "1", "whats-new__tidy_md": "Nothing to see."})
            self.assertEqual(run("check").returncode, 0)
            self.assertEqual(run("write", first).stdout, "Nothing new to try in this build.\n\nAlso new lately:\n• Draw one. Tap the pencil.\n")
            commit(**{"Poopalz__a": "2"})
            told = run("check"); self.assertEqual(told.returncode, 1); self.assertIn("tells testers nothing", told.stdout)
            commit(**{"Poopalz__a": "3", "whats-new__hats_md": "Hats for poos. Look on Me."})
            self.assertEqual(run("write", quiet).stdout, "New to try:\n• Hats for poos. Look on Me.\n\nAlso new lately:\n• Draw one. Tap the pencil.\n")


if __name__ == "__main__": unittest.main()
