-- Which of our lines somebody's last push of each kind had, so the next one is different. `kind` is 'reaction', 'picture',
-- 'pal', 'ask' or a poo type.
CREATE TABLE said (
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  kind TEXT NOT NULL,
  line INTEGER NOT NULL,
  PRIMARY KEY (account_id, kind)
);
