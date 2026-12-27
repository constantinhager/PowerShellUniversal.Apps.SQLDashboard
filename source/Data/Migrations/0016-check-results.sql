-- WP16 slice 2 (spec V1 to V4, plan P52 to P54): the check results PSU
-- accepted from Upload result on Customer > Requests.
--
-- A result file of Install-SqlServer.ps1 -CheckOnly is signed with a key of
-- the profile that sets the manual channel. PSU keeps each accepted result
-- with its nonce, so the same file is refused when it comes again (V3), and
-- with its body, which holds object names and states only (V4). A refused
-- file is not stored; the log keeps the uploader and the reason.

CREATE TABLE CheckResult (
    Id           TEXT NOT NULL PRIMARY KEY,
    Nonce        TEXT NOT NULL UNIQUE,
    DefinitionId TEXT NOT NULL REFERENCES InstallDefinition (Id),
    PackageId    TEXT NOT NULL REFERENCES Package (Id),
    KeyId        TEXT NOT NULL REFERENCES SigningKey (KeyId),
    Collector    TEXT NOT NULL,
    CollectedAt  TEXT NOT NULL,
    UploadedAt   TEXT NOT NULL,
    UploadedBy   TEXT NOT NULL,
    FileName     TEXT NOT NULL,
    Body         TEXT NOT NULL CHECK (json_valid(Body))
) STRICT;

CREATE INDEX IX_CheckResult_DefinitionId ON CheckResult (DefinitionId, CollectedAt);
