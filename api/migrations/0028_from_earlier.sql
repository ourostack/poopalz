-- One they added after it happened: nobody was told, and it can't count against a streak (streaks.ts).
ALTER TABLE drops ADD COLUMN earlier INTEGER NOT NULL DEFAULT 0;
-- When it was before they changed its time, until both are over two days old. How long a pal has to answer it goes by this.
ALTER TABLE drops ADD COLUMN first_at TEXT;
