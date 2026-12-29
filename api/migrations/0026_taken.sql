-- What a phone missed can wait in two places at once: here, and in Unsent when the answer to saving it got lost. Each
-- ping has a name, so whichever sends it first is the only one. Null on what an older Worker kept.
ALTER TABLE missed ADD COLUMN ping TEXT;
-- The pings that opening the app took from missed, and which go at it. They're forgotten after two days.
CREATE TABLE taken (
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  ping TEXT NOT NULL,
  go TEXT NOT NULL,
  at TEXT NOT NULL,
  PRIMARY KEY (account_id, ping)
);
-- Everybody told of the 🚨 was told how it ended, so nobody still waiting to hear of the 🚨 needs to.
ALTER TABLE drops ADD COLUMN landed_to_all INTEGER NOT NULL DEFAULT 0;
