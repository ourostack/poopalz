-- Keys the app made on a phone, which Apple says belong to our real app. Not tied to an account.
CREATE TABLE app_keys (
  key_id TEXT PRIMARY KEY,
  public_key TEXT NOT NULL,
  -- How many times the phone has signed with it. It only goes up, so nothing signed can be sent twice.
  counter INTEGER NOT NULL DEFAULT 0,
  used_at TEXT NOT NULL
);
CREATE INDEX app_keys_used ON app_keys(used_at);

-- Random text the phone signs, each good once.
CREATE TABLE app_challenges (
  challenge TEXT PRIMARY KEY,
  expires_at TEXT NOT NULL
);
CREATE INDEX app_challenges_expires ON app_challenges(expires_at);
