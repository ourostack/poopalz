-- The private gut log as one encrypted blob per account. Only the person's own phones hold the key, so nothing here can be read.
CREATE TABLE gut_logs (
  account_id TEXT PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
  version    INTEGER NOT NULL,
  key_id     TEXT NOT NULL,                -- names the key without giving it away: the start of its SHA-256
  blob       TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
