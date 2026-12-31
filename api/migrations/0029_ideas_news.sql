-- Where the idea board sends "there's news" for this account (src/ideas.ts). A random address, so whoever has it can only say that.
ALTER TABLE accounts ADD COLUMN ideas_news TEXT;
CREATE UNIQUE INDEX accounts_ideas_news ON accounts(ideas_news);
