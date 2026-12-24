-- Which loo somebody is in now: the live screen a drop opened, which pals going at the same time share. One each, and it
-- goes when they leave. `drop_id` is the drop they're there with, or null for somebody visiting.
CREATE TABLE here (
  account_id TEXT PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
  loo        TEXT NOT NULL,
  drop_id    TEXT REFERENCES drops(id) ON DELETE CASCADE,
  at         TEXT NOT NULL
);
CREATE INDEX here_drop ON here(drop_id);
