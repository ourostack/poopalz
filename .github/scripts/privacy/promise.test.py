#!/usr/bin/env python3
"""python3 .github/scripts/privacy/promise.test.py"""
import datetime, os, subprocess, sys, tempfile, unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import promise

(PAGE, HEALTH), SQL, NOTE = promise.PAGES, "api/migrations/0024_shoe.sql", "privacy-changes/shoe.md"
NOW = datetime.datetime.now(datetime.timezone.utc)
TODAY = f"{NOW:%B} {NOW.day}, {NOW.year}"
NOBODY = "Nobody needs telling: it says nothing about a person."


def page(keeps="your name", date="December 27, 2020"):
    return f"<title>x</title><main><p>Effective {date}, for the apps.</p><p>We keep {keeps}.</p><p>We'll tell you in the app before we keep more. Bye.</p></main>"


class Promise(unittest.TestCase):
    def change(self, **files):
        """What the check says about a pull request with these files, on a main that has the page."""
        with tempfile.TemporaryDirectory() as d:
            def git(*a): subprocess.run(["git", "-C", d, "-c", "user.name=t", "-c", "user.email=t@example.com", *a], check=True, capture_output=True)
            def commit(files):
                for path, text in files.items():
                    path = os.path.join(d, path); os.makedirs(os.path.dirname(path), exist_ok=True)
                    with open(path, "w") as f: f.write(text)
                git("add", "-A"); git("commit", "-qm", "x")
            git("init", "-q"); commit({PAGE: page(), HEALTH: page().replace("keep more", "keep more, and ask first about health")}); commit(files)
            ran = subprocess.run([sys.executable, "-I", os.path.join(HERE, "promise.py")], cwd=d, capture_output=True, text=True)
            self.assertEqual(ran.stderr, "")
            self.assertEqual(ran.returncode, 1 if "::error::" in ran.stdout else 0)
            return ran.stdout

    def test_a_new_line_on_the_page_needs_a_date_and_an_answer(self):
        said = self.change(**{PAGE: page("your name and shoe size")})
        self.assertIn("still says Effective December 27, 2020", said)
        self.assertIn("We'll tell you in the app before we keep more.", said)
        self.assertIn("still says", self.change(**{PAGE: page("your shoe size"), NOTE: NOBODY}))
        self.assertIn("doesn't say whether", self.change(**{PAGE: page("your shoe size", TODAY)}))
        self.assertIn("is kept", self.change(**{PAGE: page("your shoe size", TODAY), NOTE: NOBODY}))

    def test_the_promise_quoted_is_the_one_people_have_now(self):
        self.assertIn("before we keep more", self.change(**{PAGE: page().replace("We'll tell you in the app before we keep more.", "")}))

    def test_the_health_page_counts_too(self):
        said = self.change(**{HEALTH: page("your shoe size", TODAY)})
        self.assertIn("ask first about health", said)
        self.assertIn("is kept", self.change(**{HEALTH: page("your shoe size", TODAY), NOTE: "Asked in the app: before the first shoe is saved."}))

    def test_keeping_more_counts_even_if_the_page_is_forgotten(self):
        for sql in ("CREATE TABLE shoes (size TEXT);", "alter table users\nadd column shoe TEXT;"):
            self.assertIn(SQL, self.change(**{SQL: sql}))
        self.assertIn("is kept", self.change(**{SQL: "CREATE TABLE shoes (size TEXT);", NOTE: "Told in the app: on Me, the first time it opens."}))
        self.assertIn("Apple", self.change(**{promise.APPLE: "<plist/>"}))

    def test_other_changes_go_through(self):
        self.assertIn("is kept", self.change(**{SQL: "-- no CREATE TABLE here\nCREATE INDEX a ON b(c);", "Poopalz/A.swift": "x"}))
        self.assertIn("is kept", self.change(**{PAGE: page().replace("<p>", "<p class=\"small\">").replace("<title>x", "<title>y")}))

    def test_an_answer_says_where_or_why(self):
        for text in ("Nobody needs telling.", "Nobody needs telling: no.", "It's fine, honestly it is.", NOBODY + "\n\nMore."):
            self.assertIn("should be one line", self.change(**{NOTE: text}), text)


if __name__ == "__main__": unittest.main()
