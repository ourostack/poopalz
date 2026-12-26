-- The public half of each phone's key for the inner bowl. The private half never leaves its owner's phones.
CREATE TABLE bowl_keys (
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  key TEXT NOT NULL,
  at TEXT NOT NULL,
  PRIMARY KEY (account_id, key)
);
-- Somebody's private details, locked for one pal who was told about the drop: {"<key id>": "<blob>"}. We can't open them.
ALTER TABLE drop_recipients ADD COLUMN details TEXT;
-- Whether they've had a push about it. They get one for each drop, however often it changes or comes back.
ALTER TABLE drop_recipients ADD COLUMN details_told INTEGER NOT NULL DEFAULT 0;
