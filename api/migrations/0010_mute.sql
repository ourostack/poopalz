-- Muting a pal: no pushes from them. They stay pals, and aren't told.
ALTER TABLE pals ADD COLUMN muted INTEGER NOT NULL DEFAULT 0;
