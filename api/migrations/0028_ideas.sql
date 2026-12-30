-- Which ideas on the idea board are this account's (src/ideas.ts). A random code, made the first time their app asks who they are.
ALTER TABLE accounts ADD COLUMN ideas_code TEXT;
-- The codes of deleted accounts, until the idea board says their ideas are gone.
CREATE TABLE ideas_to_delete (
  code TEXT PRIMARY KEY,
  at TEXT NOT NULL
);
