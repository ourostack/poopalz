-- SQLite can't change a CHECK, so each table is made again.
CREATE TABLE identities_new (
  kind          TEXT NOT NULL CHECK (kind IN ('apple', 'google', 'email')),
  subject       TEXT NOT NULL,
  account_id    TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  refresh_token TEXT,                      -- Apple's, kept only to revoke it when the account is deleted
  created_at    TEXT NOT NULL,
  PRIMARY KEY (kind, subject)
);
INSERT INTO identities_new SELECT kind, subject, account_id, refresh_token, created_at FROM identities;
DROP TABLE identities;
ALTER TABLE identities_new RENAME TO identities;
CREATE INDEX identities_account ON identities(account_id);

-- One row per install. apns_token holds an Android phone's FCM token too: the Worker that is live while this runs
-- still reads the column by that name.
CREATE TABLE devices_new (
  apns_token  TEXT PRIMARY KEY,
  account_id  TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  environment TEXT NOT NULL CHECK (environment IN ('sandbox', 'production', 'fcm')),
  updated_at  TEXT NOT NULL
);
INSERT INTO devices_new SELECT apns_token, account_id, environment, updated_at FROM devices;
DROP TABLE devices;
ALTER TABLE devices_new RENAME TO devices;
CREATE INDEX devices_account ON devices(account_id);
