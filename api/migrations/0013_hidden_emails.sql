-- Apple didn't always mark a Hide My Email address as private, so some were kept as an email sign-in. We say we don't
-- keep those. Everyone here also has their Apple sign-in, which is how they get back in.
DELETE FROM identities WHERE kind = 'email' AND lower(subject) LIKE '%@privaterelay.appleid.com'
  AND account_id IN (SELECT account_id FROM identities WHERE kind = 'apple');
