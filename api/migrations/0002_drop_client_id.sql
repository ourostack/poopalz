-- An app's own id for a drop, so a retried send from its outbox never makes a second drop.
ALTER TABLE drops ADD COLUMN client_id TEXT;
CREATE UNIQUE INDEX drops_client ON drops(from_id, client_id) WHERE client_id IS NOT NULL;
