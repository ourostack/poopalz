-- Daily totals PostHog is told about, from phones whose owners have been told that it is. It hears once the day is over.
-- Kept five weeks after that, in case it lost them. `event_counts` has them too, and everything PostHog never gets.
CREATE TABLE shared_counts (
  day   TEXT NOT NULL,
  name  TEXT NOT NULL,
  count INTEGER NOT NULL,
  sent  INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (day, name)
);
