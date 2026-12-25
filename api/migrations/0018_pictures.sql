-- A genmoji, sticker or drawing somebody sent their pals about one poo, drawn small by their phone.
CREATE TABLE pictures (
  id      TEXT PRIMARY KEY,
  drop_id TEXT NOT NULL REFERENCES drops(id) ON DELETE CASCADE,
  from_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  png     BLOB NOT NULL,
  at      TEXT NOT NULL
);
CREATE INDEX pictures_drop ON pictures(drop_id);
CREATE INDEX pictures_from ON pictures(from_id);

ALTER TABLE reactions ADD COLUMN picture TEXT;
