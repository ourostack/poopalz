-- Keys the app made on a phone, which Apple says belong to our real app. Not tied to an account.
CREATE TABLE app_keys (
  key_id TEXT PRIMARY KEY,
  public_key TEXT NOT NULL,
  -- Only the day. A time would match the account made in the same moment, and say whose key it is.
  used_on TEXT NOT NULL
);
CREATE INDEX app_keys_used ON app_keys(used_on);

-- Random text the phone signs, each good once.
CREATE TABLE app_challenges (
  challenge TEXT PRIMARY KEY,
  expires_at TEXT NOT NULL
);
CREATE INDEX app_challenges_expires ON app_challenges(expires_at);
