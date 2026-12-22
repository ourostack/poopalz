-- "Let pals find me", off until you turn it on. Your emails' hashes are here only while it's on.
ALTER TABLE accounts ADD COLUMN findable INTEGER NOT NULL DEFAULT 0;
CREATE TABLE findable_emails (
  hash       TEXT PRIMARY KEY,             -- HMAC of the email's SHA-256, keyed by CONTACT_PEPPER
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE
);
CREATE INDEX findable_emails_account ON findable_emails(account_id);

-- The email an invite went to, hashed the same way, so it finds that person when they sign up. Cleared after 90 days.
ALTER TABLE invites ADD COLUMN to_hash TEXT;
CREATE INDEX invites_to ON invites(to_hash);
-- The invite a request came from, so accepting it marks that invite joined.
ALTER TABLE requests ADD COLUMN code TEXT;

-- Suggestions you hid. They stay hidden.
CREATE TABLE hidden (
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  hidden_id  TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  PRIMARY KEY (account_id, hidden_id)
);
CREATE INDEX hidden_hidden ON hidden(hidden_id);
