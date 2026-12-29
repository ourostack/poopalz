-- The keys of poos somebody deleted, so a phone that hadn't heard can't send one again. Kept two days: a drop more than a
-- day old is refused anyway.
CREATE TABLE deleted_drops (
  from_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  key TEXT NOT NULL,
  at TEXT NOT NULL,
  PRIMARY KEY (from_id, key)
);
