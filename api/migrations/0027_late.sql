-- A pal who came in on a poo after whoever had it flushed, and what they chucked in, until they've seen it (loo.ts).
CREATE TABLE late (
  drop_id TEXT NOT NULL REFERENCES drops(id) ON DELETE CASCADE,
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  -- The loo they last came in to.
  loo TEXT NOT NULL DEFAULT '',
  -- Empty until their phone gets there.
  came_at TEXT NOT NULL,
  -- When they last chucked something, or came.
  left_at TEXT NOT NULL,
  things TEXT NOT NULL DEFAULT '[]',
  seen INTEGER NOT NULL DEFAULT 0,
  pinged INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (drop_id, account_id)
);
CREATE INDEX late_account ON late (account_id);
CREATE INDEX late_loo ON late (loo);
-- The loo they all meet in, so two who come at the same moment do.
ALTER TABLE drops ADD COLUMN late_loo TEXT;
-- Their app can take them back in, so a pal who comes late may be told that what they leave will be seen.
ALTER TABLE accounts ADD COLUMN comes_back INTEGER NOT NULL DEFAULT 0;
