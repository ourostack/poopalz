-- Sign-in by phone number. SQLite can't change a CHECK, so the table is rebuilt without the one on `kind`: signin.ts
-- decides which kinds there are ('apple', 'email', 'phone').
CREATE TABLE identities_new (
  kind          TEXT NOT NULL,
  subject       TEXT NOT NULL,             -- Apple's ID for them, an email address, or a number like +15550100123
  account_id    TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  refresh_token TEXT,                      -- Apple's, kept only to revoke it when the account is deleted
  created_at    TEXT NOT NULL,
  PRIMARY KEY (kind, subject)
);
INSERT INTO identities_new (kind, subject, account_id, refresh_token, created_at)
  SELECT kind, subject, account_id, refresh_token, created_at FROM identities;
DROP TABLE identities;
ALTER TABLE identities_new RENAME TO identities;
CREATE INDEX identities_account ON identities(account_id);

-- The six-digit code sent with a link: one row, so using either spends both.
ALTER TABLE proofs ADD COLUMN code_hash TEXT;
ALTER TABLE proofs ADD COLUMN tries INTEGER NOT NULL DEFAULT 0;
CREATE INDEX proofs_challenge ON proofs(challenge);
