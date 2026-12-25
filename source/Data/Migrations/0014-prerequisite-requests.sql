-- WP15 (phase 2 plan P47 to P50): the role of an owner team and the
-- prerequisite requests with their timeline.
--
-- An owner team's identity group is a CustomerRole with the permission
-- OwnerTeam and the team in OwnerTeamId; its PSU role is
-- <Customer>-OwnerTeam-<Team>. SQLite cannot change a CHECK constraint, so the
-- table is rebuilt with its rows and index.

CREATE TABLE CustomerRole_New (
    Id            TEXT NOT NULL PRIMARY KEY,
    CustomerId    TEXT NOT NULL REFERENCES Customer (Id),
    RoleName      TEXT NOT NULL COLLATE NOCASE UNIQUE,
    Permission    TEXT NOT NULL CHECK (Permission IN ('Read', 'Author', 'Admin', 'StepMaintainer', 'OwnerTeam')),
    IdentityGroup TEXT NOT NULL,
    OwnerTeamId   TEXT REFERENCES OwnerTeam (Id),
    CHECK ((Permission = 'OwnerTeam') = (OwnerTeamId IS NOT NULL))
) STRICT;

INSERT INTO CustomerRole_New (Id, CustomerId, RoleName, Permission, IdentityGroup)
SELECT Id, CustomerId, RoleName, Permission, IdentityGroup FROM CustomerRole;

DROP TABLE CustomerRole;
ALTER TABLE CustomerRole_New RENAME TO CustomerRole;
CREATE INDEX IX_CustomerRole_CustomerId ON CustomerRole (CustomerId);
CREATE UNIQUE INDEX UX_CustomerRole_OwnerTeamId ON CustomerRole (OwnerTeamId) WHERE OwnerTeamId IS NOT NULL;

-- A request is created when a package is generated (P47) and moves to the
-- package of a newer version while that version still needs it (P48).
-- RequestKey is the team, the step, and the objects as canonical JSON. The
-- team's name stays with the request, so its history outlives a removed team.
CREATE TABLE PrerequisiteRequest (
    Id                  TEXT NOT NULL PRIMARY KEY,
    DefinitionId        TEXT NOT NULL REFERENCES InstallDefinition (Id),
    DefinitionVersionId TEXT NOT NULL REFERENCES DefinitionVersion (Id),
    PackageId           TEXT NOT NULL REFERENCES Package (Id),
    OwnerTeamId         TEXT REFERENCES OwnerTeam (Id) ON DELETE SET NULL,
    TeamName            TEXT NOT NULL,
    StepName            TEXT NOT NULL,
    Status              TEXT NOT NULL CHECK (Status IN ('Created', 'Sent', 'Checking', 'Verified', 'CheckFailed', 'Attested', 'Cancelled')),
    RequestKey          TEXT NOT NULL,
    Title               TEXT NOT NULL,
    Objects             TEXT NOT NULL CHECK (json_valid(Objects)),
    Markdown            TEXT NOT NULL,
    Script              TEXT NOT NULL,
    CreatedAt           TEXT NOT NULL,
    UpdatedAt           TEXT NOT NULL,
    LastCheckedAt       TEXT
) STRICT;

CREATE INDEX IX_PrerequisiteRequest_DefinitionId ON PrerequisiteRequest (DefinitionId, Status);
CREATE INDEX IX_PrerequisiteRequest_OwnerTeamId ON PrerequisiteRequest (OwnerTeamId, Status);

-- Every change of a request, in order: who or what (Source), the status it
-- set (empty when it set none, for example a download), and a message.
CREATE TABLE RequestEvent (
    Id        TEXT NOT NULL PRIMARY KEY,
    RequestId TEXT NOT NULL REFERENCES PrerequisiteRequest (Id),
    At        TEXT NOT NULL,
    Source    TEXT NOT NULL,
    Status    TEXT NOT NULL,
    Message   TEXT NOT NULL
) STRICT;

CREATE INDEX IX_RequestEvent_RequestId ON RequestEvent (RequestId, At);
