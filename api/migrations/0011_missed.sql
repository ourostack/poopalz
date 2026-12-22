-- Pushes that reached none of someone's phones, usually because they hadn't said yes to notifications yet.
-- They go out when a phone registers, or after two days not at all.
CREATE TABLE missed (
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  from_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  kind TEXT NOT NULL,
  payload TEXT NOT NULL,
  created_at TEXT NOT NULL,
  PRIMARY KEY (account_id, from_id, kind)
);
