#!/usr/bin/env python3
"""python3 .github/scripts/privacy/promise.test.py"""
import datetime, os, subprocess, sys, tempfile, unittest, zoneinfo

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import promise

(PAGE, HEALTH), SQL, NOTE = promise.PAGES, "api/migrations/0024_shoe.sql", "privacy-changes/shoe.md"
NOW = datetime.datetime.now(zoneinfo.ZoneInfo("America/Los_Angeles"))
def day(ago=0): then = NOW - datetime.timedelta(days=ago); return f"{then:%B} {then.day}, {then.year}"
TODAY = day()
NOBODY = "Nobody needs telling: it says nothing about a person."


def page(keeps="your name", date="December 27, 2020"):
    return f"<Site title=\"x\"><p>Effective {date}, for the apps.</p><p>We keep {keeps}.</p><p>We'll tell you in the app before we keep more. Bye.</p></Site>"


HEALTHY = page().replace("keep more", "keep more, and ask first about health").replace("Effective", "This is our policy, effective")


class Promise(unittest.TestCase):
    def change(self, main=None, **files):
        """What the check says about a pull request with these files, on a main that has the page."""
        with tempfile.TemporaryDirectory() as d:
            def git(*a): subprocess.run(["git", "-C", d, "-c", "user.name=t", "-c", "user.email=t@example.com", *a], check=True, capture_output=True)
            def commit(files):
                for path, text in files.items():
                    path = os.path.join(d, path); os.makedirs(os.path.dirname(path), exist_ok=True)
                    with open(path, "w") as f: f.write(text)
                git("add", "-A"); git("commit", "-qm", "x")
            git("init", "-q"); commit(main or {PAGE: page(), HEALTH: HEALTHY}); commit(files)
            ran = subprocess.run([sys.executable, "-I", os.path.join(HERE, "promise.py")], cwd=d, capture_output=True, text=True)
            self.assertEqual(ran.stderr, "")
            self.assertEqual(ran.returncode, 1 if "::error::" in ran.stdout else 0)
            return ran.stdout

    def test_a_new_line_on_the_page_needs_a_date_and_an_answer(self):
        said = self.change(**{PAGE: page("your name and shoe size")})
        self.assertIn("still says December 27, 2020", said)
        self.assertIn("We'll tell you in the app before we keep more.", said)
        self.assertIn("still says", self.change(**{PAGE: page("your shoe size"), NOTE: NOBODY}))
        self.assertIn("doesn't say whether", self.change(**{PAGE: page("your shoe size", TODAY)}))
        self.assertIn("is kept", self.change(**{PAGE: page("your shoe size", TODAY), NOTE: NOBODY}))

    def test_a_date_left_alone_is_only_right_today(self):
        for ago, fine in ((0, True), (1, False)):
            self.assertEqual(promise.stale(page("more", day(ago)), page("less", day(ago)), NOW.date()) is None, fine)
        self.assertIsNone(promise.stale(page("more", day(1)), page("less"), NOW.date()))

    def test_the_promise_quoted_is_the_one_people_have_now(self):
        self.assertIn("before we keep more", self.change(**{PAGE: page().replace("We'll tell you in the app before we keep more.", "")}))

    def test_the_health_page_counts_too(self):
        said = self.change(**{HEALTH: HEALTHY.replace("your name", "your shoe size").replace("December 27, 2020", TODAY)})
        self.assertIn("ask first about health", said)
        self.assertIn("is kept", self.change(**{HEALTH: HEALTHY.replace("your name", "your shoe size").replace("December 27, 2020", TODAY), NOTE: "Asked in the app: before the first shoe is saved."}))

    def test_words_a_page_takes_from_the_shared_file_count_too(self):
        main = {PAGE: page().replace("<Site", 'import { strangersCan } from "@/lib/strangers";\n<Site', 1), HEALTH: HEALTHY, promise.SHARED: 'export const strangersCan = "your hat";\n'}
        said = self.change(main, **{promise.SHARED: 'export const strangersCan = "your shoes";\n'})
        self.assertIn("privacy.astro has new words but still says December 27, 2020", said)
        self.assertNotIn("health-privacy.astro has", said)
        self.assertIn("is kept", self.change(main, **{promise.SHARED: '/** A comment. */\nexport const strangersCan = "your hat";\n'}))

    def test_keeping_more_counts_even_if_the_page_is_forgotten(self):
        said = self.change(**{PAGE: page("your shoe size", TODAY), SQL: "CREATE TABLE shoes (size TEXT);", promise.APPLE: "<plist/>"})
        for reason in (PAGE, SQL, promise.APPLE): self.assertIn(reason, said)

        def more(path, now, before=""): return next(promise.keeps_more(p, now, before) for at, p in promise.MORE.items() if promise.re.fullmatch(at, path))
        for sql in ("create virtual table a using fts5(b);", "ALTER TABLE users\nADD COLUMN shoe TEXT;", "ALTER TABLE users ADD shoe TEXT;"): self.assertTrue(more(SQL, sql), sql)
        for sql in ("-- no CREATE TABLE here\nCREATE INDEX a ON b(c);", "ALTER TABLE a RENAME COLUMN b TO c; -- ADD"): self.assertFalse(more(SQL, sql), sql)
        toml, has = "api/wrangler.toml", "invocation_logs = false # true\n[[d1_databases]]\nbinding = \"DB\"\n"
        self.assertFalse(more(toml, has + "[[ratelimits]]\nname = \"X\"\n[vars]\nA = \"b\"", has))
        for new in (has + "[[r2_buckets]]\n", has + "[[d1_databases]]\n", has.replace("= false", "= true")): self.assertTrue(more(toml, new, has), new)
        self.assertTrue(more("Poopalz/Support/Info.plist", "NSCameraUsageDescription NSMotionUsageDescription", "NSCameraUsageDescription"))
        self.assertFalse(more("Poopalz/Support/Info.plist", "NSCameraUsageDescription Say cheese", "NSCameraUsageDescription"))

    def test_keeping_more_is_fine_with_an_answer(self):
        self.assertIn("is kept", self.change(**{SQL: "CREATE TABLE shoes (size TEXT);", NOTE: "Told in the app: on Me, the first time it opens."}))

    def test_other_changes_go_through(self):
        self.assertIn("is kept", self.change(**{PAGE: page().replace("<p>", "<p class=\"small\">").replace("name.", "<a href=\"/\">name</a>.").replace("title=\"x", "title=\"y"),
                                                SQL: "CREATE INDEX a ON b(c);", "Poopalz/A.swift": "x"}))

    def test_moving_the_page_to_astro_only_counts_if_its_words_change(self):
        was = {promise.PAGES[PAGE]: page().replace("<Site title=\"x\">", "<title>x</title><header>Menu</header><main>").replace("</Site>", "</main>")}
        self.assertIn("is kept", self.change(was, **{PAGE: page()}))
        self.assertIn("doesn't say whether", self.change(was, **{PAGE: page("your shoe size", TODAY)}))

    def test_an_answer_says_where_or_why(self):
        for text in ("Nobody needs telling.", "Nobody needs telling: no.", "It's fine, honestly it is.", NOBODY + "\n\nMore."):
            self.assertIn("should be one line", self.change(**{NOTE: text}), text)


if __name__ == "__main__": unittest.main()
