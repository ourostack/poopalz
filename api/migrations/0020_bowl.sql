-- The public half of each phone's key for the inner bowl. The private half never leaves its owner's phones.
CREATE TABLE bowl_keys (
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  key TEXT NOT NULL,
  at TEXT NOT NULL,
  PRIMARY KEY (account_id, key)
);
-- Somebody's private details, locked for one pal who was told about the drop: {"<key id>": "<blob>"}. We can't open them.
ALTER TABLE drop_recipients ADD COLUMN details TEXT;
