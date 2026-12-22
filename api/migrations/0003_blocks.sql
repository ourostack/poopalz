-- Someone you blocked: the pair can't be pals again. A report is a block with a time in reported_at.
CREATE TABLE blocks (
  account_id  TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  blocked_id  TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  created_at  TEXT NOT NULL,
  reported_at TEXT,
  PRIMARY KEY (account_id, blocked_id)
);
CREATE INDEX blocks_blocked ON blocks(blocked_id);
