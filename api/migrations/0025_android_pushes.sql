-- Android phones. apns_token holds a phone's Firebase token too, with 'fcm' as its environment: the Worker that is live
-- while this runs still reads the column by that name. SQLite can't change a CHECK, so the table is rebuilt.
CREATE TABLE devices_new (
  apns_token  TEXT PRIMARY KEY,
  account_id  TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  environment TEXT NOT NULL CHECK (environment IN ('sandbox', 'production', 'fcm')),
  updated_at  TEXT NOT NULL
);
INSERT INTO devices_new (apns_token, account_id, environment, updated_at) SELECT apns_token, account_id, environment, updated_at FROM devices;
DROP TABLE devices;
ALTER TABLE devices_new RENAME TO devices;
CREATE INDEX devices_account ON devices(account_id);
