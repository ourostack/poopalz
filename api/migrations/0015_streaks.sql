-- The date where somebody was when they went, as their phone gave it. Null from an old build: then it's the UTC date.
ALTER TABLE drops ADD COLUMN day TEXT;

-- A pal who was told about a drop and answered it within two days: reacted, came in, or went too. Streaks are worked out
-- from these (streaks.ts), so nothing here can count twice.
CREATE TABLE answers (
  drop_id    TEXT NOT NULL REFERENCES drops(id) ON DELETE CASCADE,
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  PRIMARY KEY (drop_id, account_id)
);
CREATE INDEX answers_account ON answers(account_id);

INSERT INTO answers (drop_id, account_id)
  SELECT r.drop_id, r.from_id FROM reactions r JOIN drops d ON d.id = r.drop_id
  WHERE r.from_id <> d.from_id AND julianday(r.at) - julianday(d.at) < 2;
