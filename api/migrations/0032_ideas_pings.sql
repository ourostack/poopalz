-- Whether this account wants pings about its ideas (src/ideas.ts). On until they turn it off in Settings.
ALTER TABLE accounts ADD COLUMN ideas_pings INTEGER NOT NULL DEFAULT 1;
