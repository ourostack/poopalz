-- The key a 🚨 landed with. Its own stays in client_id, so a late retry of either finds it.
ALTER TABLE drops ADD COLUMN landed_id TEXT;
CREATE UNIQUE INDEX drops_landed ON drops(from_id, landed_id) WHERE landed_id IS NOT NULL;
