-- The line of ours every pal was sent, so rewording lines.json changes no old poo. {name} is left in it, so a name we
-- replace after a report goes from here too. Null when their own words went, and on poos from before this.
ALTER TABLE drops ADD COLUMN our_line TEXT;
