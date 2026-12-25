-- WP16 (phase 2 plan P51, P24): the verification channel of a profile and
-- the signing keys of the manual channel.
--
-- A profile of any layer may set the channel (Manual or Direct); the later
-- layer wins, and a definition without one uses Manual. The profile that sets
-- Manual owns the keys its run hosts sign the check results with. PSU keeps
-- each key in its secret vault under SecretName; this table holds only the
-- metadata. A key is valid for 90 days. AcceptedUntil starts as ExpiresAt; a
-- rotation lowers it for the older keys to 7 days ahead, never past the
-- expiry, and a revocation to the moment of the revocation.

ALTER TABLE Profile ADD COLUMN VerificationChannel TEXT CHECK (VerificationChannel IS NULL OR VerificationChannel IN ('Manual', 'Direct'));

CREATE TABLE SigningKey (
    KeyId         TEXT NOT NULL PRIMARY KEY,
    ProfileId     TEXT NOT NULL REFERENCES Profile (Id),
    SecretName    TEXT NOT NULL UNIQUE,
    CreatedAt     TEXT NOT NULL,
    CreatedBy     TEXT NOT NULL,
    ExpiresAt     TEXT NOT NULL,
    AcceptedUntil TEXT NOT NULL,
    RevokedAt     TEXT,
    RevokedBy     TEXT
) STRICT;

CREATE INDEX IX_SigningKey_ProfileId ON SigningKey (ProfileId);
