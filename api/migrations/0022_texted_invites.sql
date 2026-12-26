-- An HMAC of the number an invite was texted to, so it's waiting when they sign up with that number. Kept for 90 days at
-- most, like to_hash.
ALTER TABLE invites ADD COLUMN to_phone_hash TEXT;
CREATE INDEX invites_to_phone ON invites(to_phone_hash);
