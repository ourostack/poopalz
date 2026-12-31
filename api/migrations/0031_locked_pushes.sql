-- Browsers get pushes too: apns_token holds the address a browser gives us to send them to, with 'web' as its environment.
-- `keys` is what an Android phone or a browser gives us to lock its pushes with (src/lock.ts), and neither is kept without.
-- No Android app has registered a phone yet, so the ones without keys were only tried out.
CREATE TABLE devices_new (
  apns_token  TEXT PRIMARY KEY,
  account_id  TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  environment TEXT NOT NULL CHECK (environment IN ('sandbox', 'production', 'fcm', 'web')),
  updated_at  TEXT NOT NULL,
  keys        TEXT,
  CHECK ((environment IN ('fcm', 'web')) = (keys IS NOT NULL))
);
INSERT INTO devices_new (apns_token, account_id, environment, updated_at) SELECT apns_token, account_id, environment, updated_at FROM devices WHERE environment != 'fcm';
DROP TABLE devices;
ALTER TABLE devices_new RENAME TO devices;
CREATE INDEX devices_account ON devices(account_id);
