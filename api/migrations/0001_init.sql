-- Poopalz social backend. Only the poo type is ever stored or shared:
-- no health detail (Bristol type, colour, blood, pain) exists in this schema.

CREATE TABLE accounts (
  id          TEXT PRIMARY KEY,
  token_hash  TEXT NOT NULL UNIQUE,          -- SHA-256 hex of the bearer token
  name        TEXT NOT NULL,
  handle      TEXT NOT NULL UNIQUE,
  invite_code TEXT NOT NULL UNIQUE,
  poo_count   INTEGER NOT NULL DEFAULT 0,
  created_at  TEXT NOT NULL
);

CREATE TABLE devices (
  apns_token  TEXT PRIMARY KEY,
  account_id  TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  environment TEXT NOT NULL CHECK (environment IN ('sandbox', 'production')),
  updated_at  TEXT NOT NULL
);
CREATE INDEX devices_account ON devices(account_id);

-- Stored in both directions so a pal lookup is one indexed read.
CREATE TABLE pals (
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  pal_id     TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  created_at TEXT NOT NULL,
  PRIMARY KEY (account_id, pal_id)
);
CREATE INDEX pals_pal ON pals(pal_id);

CREATE TABLE drops (
  id      TEXT PRIMARY KEY,
  from_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  type    TEXT NOT NULL,
  at      TEXT NOT NULL
);
CREATE INDEX drops_from_at ON drops(from_id, at);

CREATE TABLE drop_recipients (
  drop_id TEXT NOT NULL REFERENCES drops(id) ON DELETE CASCADE,
  to_id   TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  PRIMARY KEY (drop_id, to_id)
);
CREATE INDEX drop_recipients_to ON drop_recipients(to_id);

CREATE TABLE reactions (
  drop_id TEXT NOT NULL REFERENCES drops(id) ON DELETE CASCADE,
  from_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  emoji   TEXT NOT NULL,
  at      TEXT NOT NULL,
  PRIMARY KEY (drop_id, from_id)
);
CREATE INDEX reactions_from ON reactions(from_id);

-- Fixed-window counters. key = "<bucket>:<subject>:<window>".
CREATE TABLE rate_limits (
  key        TEXT PRIMARY KEY,
  count      INTEGER NOT NULL,
  expires_at INTEGER NOT NULL
);
CREATE INDEX rate_limits_expires ON rate_limits(expires_at);
