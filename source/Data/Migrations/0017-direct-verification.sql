-- WP16 slice 3 (phase 2 plan P23, P51): the direct verification channel.
--
-- CheckData holds what PSU checks for a request of a built-in step, as JSON:
-- {"kind":"Gmsa","domain":...,"samAccountName":...,"allowed":[...]} or
-- {"kind":"Spn","domain":...,"account":...,"spns":[...]}. Requests of custom
-- steps have none; their run host's signed result verifies them. A request
-- stored before this migration gets it when its package is generated again.
--
-- VerificationRun records each direct check: by the PSU schedule every 15
-- minutes for all definitions (DefinitionId empty), or by Re-run
-- verification for one definition.

ALTER TABLE PrerequisiteRequest ADD COLUMN CheckData TEXT CHECK (CheckData IS NULL OR json_valid(CheckData));

CREATE TABLE VerificationRun (
    Id           TEXT NOT NULL PRIMARY KEY,
    DefinitionId TEXT REFERENCES InstallDefinition (Id),
    Trigger      TEXT NOT NULL CHECK (Trigger IN ('Schedule', 'User')),
    UserName     TEXT NOT NULL,
    StartedAt    TEXT NOT NULL,
    FinishedAt   TEXT NOT NULL,
    Checked      INTEGER NOT NULL,
    Changed      INTEGER NOT NULL,
    Error        TEXT NOT NULL
) STRICT;

CREATE INDEX IX_VerificationRun_StartedAt ON VerificationRun (StartedAt, DefinitionId);
