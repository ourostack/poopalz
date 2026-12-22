-- People on Android who asked to hear when Poopalz is there, from poopalz.com/android. One email, then the row goes.
CREATE TABLE waitlist (
  email       TEXT PRIMARY KEY,
  invite_code TEXT,                        -- the pal who sent them, so the invite is still there when they join
  created_at  TEXT NOT NULL
);
