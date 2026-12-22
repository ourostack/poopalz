-- An invite made for one person, so the inviter can see when they open it and join. We don't know who it was for.
CREATE TABLE invites (
  code       TEXT PRIMARY KEY,
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  created_at TEXT NOT NULL,
  opened_at  TEXT,
  joined_id  TEXT REFERENCES accounts(id) ON DELETE SET NULL
);
CREATE INDEX invites_account ON invites(account_id);
CREATE INDEX invites_joined ON invites(joined_id);

-- Someone who asked to be your pal by your handle. A declined ask stays, so asking again does nothing.
CREATE TABLE requests (
  from_id     TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  to_id       TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  created_at  TEXT NOT NULL,
  declined_at TEXT,
  PRIMARY KEY (from_id, to_id)
);
CREATE INDEX requests_to ON requests(to_id);
