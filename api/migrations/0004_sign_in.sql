-- How someone proves an account is theirs: Apple's stable ID, or an email address they opened a link from.
CREATE TABLE identities (
  kind          TEXT NOT NULL CHECK (kind IN ('apple', 'email')),
  subject       TEXT NOT NULL,
  account_id    TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  refresh_token TEXT,                      -- Apple's, kept only to revoke it when the account is deleted
  created_at    TEXT NOT NULL,
  PRIMARY KEY (kind, subject)
);
CREATE INDEX identities_account ON identities(account_id);

-- One row per sign-in after the first, whose token stays in accounts.token_hash. A new phone never signs out the old.
CREATE TABLE sessions (
  token_hash TEXT PRIMARY KEY,
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  created_at TEXT NOT NULL
);
CREATE INDEX sessions_account ON sessions(account_id);

-- A one-use secret that proves an identity: an emailed link, or a sign-in still waiting for a name and handle.
CREATE TABLE proofs (
  token_hash    TEXT PRIMARY KEY,
  kind          TEXT NOT NULL,
  subject       TEXT NOT NULL,
  email         TEXT,                      -- an address Apple verified, so email finds the same account
  refresh_token TEXT,
  challenge     TEXT,                      -- SHA-256 of a secret on the phone that asked for the link
  expires_at    TEXT NOT NULL
);
CREATE INDEX proofs_expires ON proofs(expires_at);

-- Product counts: how many, per day and build. Never who.
CREATE TABLE event_counts (
  day   TEXT NOT NULL,
  build TEXT NOT NULL,
  name  TEXT NOT NULL,
  count INTEGER NOT NULL,
  PRIMARY KEY (day, build, name)
);

-- Crash and hang reports from MetricKit: where the code stopped, with no account or install ID. Kept 90 days.
CREATE TABLE diagnostics (
  id          TEXT PRIMARY KEY,
  received_at TEXT NOT NULL,
  report      TEXT NOT NULL
);
CREATE INDEX diagnostics_received ON diagnostics(received_at);
