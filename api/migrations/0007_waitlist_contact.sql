-- The Android list takes a phone number or an email address, whichever the invite came with.
ALTER TABLE waitlist RENAME COLUMN email TO contact;   -- lowercase, or +15551234567
ALTER TABLE waitlist ADD COLUMN told_at TEXT;          -- set just before their one message goes out, so it can't go twice
