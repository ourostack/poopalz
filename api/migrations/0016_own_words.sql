-- What somebody wrote about their poo, for the pals they told. Null when one of our lines went out.
ALTER TABLE drops ADD COLUMN words TEXT;

-- Set when we replaced a name, handle or words after a report: they can't write any until we take it off.
ALTER TABLE accounts ADD COLUMN muzzled INTEGER NOT NULL DEFAULT 0;
