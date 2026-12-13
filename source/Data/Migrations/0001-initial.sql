-- Phase 1 schema (plan: Data schema for phase 1). Ids are GUID strings,
-- timestamps ISO 8601 UTC strings, and JSON columns are checked with
-- json_valid. Later phases add tables rather than change these.

CREATE TABLE Customer (
    Id        TEXT NOT NULL PRIMARY KEY,
    Name      TEXT NOT NULL COLLATE NOCASE UNIQUE,
    CreatedAt TEXT NOT NULL,
    CreatedBy TEXT NOT NULL
) STRICT;

CREATE TABLE CustomerRole (
    Id            TEXT NOT NULL PRIMARY KEY,
    CustomerId    TEXT NOT NULL REFERENCES Customer (Id),
    RoleName      TEXT NOT NULL COLLATE NOCASE UNIQUE,
    Permission    TEXT NOT NULL CHECK (Permission IN ('Read', 'Author')),
    IdentityGroup TEXT NOT NULL
) STRICT;

CREATE TABLE BaselineProfile (
    Id        INTEGER NOT NULL PRIMARY KEY CHECK (Id = 1),
    Settings  TEXT NOT NULL CHECK (json_valid(Settings)),
    UpdatedAt TEXT NOT NULL,
    UpdatedBy TEXT NOT NULL
) STRICT;

CREATE TABLE EnvironmentProfile (
    Id         TEXT NOT NULL PRIMARY KEY,
    CustomerId TEXT NOT NULL REFERENCES Customer (Id),
    Name       TEXT NOT NULL COLLATE NOCASE,
    Settings   TEXT NOT NULL CHECK (json_valid(Settings)),
    MediaMode  TEXT NOT NULL DEFAULT 'Copy' CHECK (MediaMode IN ('Copy', 'CredSsp')),
    UNIQUE (CustomerId, Name)
) STRICT;

CREATE TABLE SiteProfile (
    Id                   TEXT NOT NULL PRIMARY KEY,
    EnvironmentProfileId TEXT NOT NULL REFERENCES EnvironmentProfile (Id),
    Name                 TEXT NOT NULL COLLATE NOCASE,
    Settings             TEXT NOT NULL CHECK (json_valid(Settings)),
    UNIQUE (EnvironmentProfileId, Name)
) STRICT;

CREATE TABLE SqlVersion (
    Version           TEXT NOT NULL PRIMARY KEY,
    Name              TEXT NOT NULL,
    ExtendedEnd       TEXT NOT NULL,
    DbatoolsSupported INTEGER NOT NULL CHECK (DbatoolsSupported IN (0, 1))
) STRICT;

CREATE TABLE InstallDefinition (
    Id            TEXT NOT NULL PRIMARY KEY,
    CustomerId    TEXT NOT NULL REFERENCES Customer (Id),
    SiteProfileId TEXT REFERENCES SiteProfile (Id),
    Name          TEXT NOT NULL COLLATE NOCASE,
    Owner         TEXT NOT NULL,
    CreatedAt     TEXT NOT NULL,
    CreatedBy     TEXT NOT NULL,
    UNIQUE (CustomerId, Name)
) STRICT;

CREATE TABLE DefinitionDraft (
    DefinitionId TEXT NOT NULL REFERENCES InstallDefinition (Id),
    UserName     TEXT NOT NULL COLLATE NOCASE,
    CurrentStep  INTEGER NOT NULL,
    Answers      TEXT NOT NULL CHECK (json_valid(Answers)),
    UpdatedAt    TEXT NOT NULL,
    PRIMARY KEY (DefinitionId, UserName)
) STRICT;

CREATE TABLE DefinitionVersion (
    Id           TEXT NOT NULL PRIMARY KEY,
    DefinitionId TEXT NOT NULL REFERENCES InstallDefinition (Id),
    Version      INTEGER NOT NULL CHECK (Version > 0),
    Topology     TEXT NOT NULL CHECK (Topology IN ('Standalone', 'FCI', 'AG', 'AGOnFCI')),
    SqlVersion   TEXT NOT NULL REFERENCES SqlVersion (Version),
    Answers      TEXT NOT NULL CHECK (json_valid(Answers)),
    CreatedAt    TEXT NOT NULL,
    CreatedBy    TEXT NOT NULL,
    UNIQUE (DefinitionId, Version)
) STRICT;

-- Spec rule W4: a saved definition version is never changed or removed.
CREATE TRIGGER DefinitionVersion_NoUpdate BEFORE UPDATE ON DefinitionVersion
BEGIN
    SELECT RAISE(ABORT, 'DefinitionVersion rows are immutable.');
END;

CREATE TRIGGER DefinitionVersion_NoDelete BEFORE DELETE ON DefinitionVersion
BEGIN
    SELECT RAISE(ABORT, 'DefinitionVersion rows are immutable.');
END;

CREATE TABLE Node (
    Id                  TEXT NOT NULL PRIMARY KEY,
    DefinitionVersionId TEXT NOT NULL REFERENCES DefinitionVersion (Id),
    ComputerName        TEXT NOT NULL COLLATE NOCASE,
    NodeOrder           INTEGER NOT NULL CHECK (NodeOrder > 0),
    MemoryGB            INTEGER CHECK (MemoryGB > 0),
    LogicalCores        INTEGER CHECK (LogicalCores > 0),
    Volumes             TEXT NOT NULL CHECK (json_valid(Volumes)),
    Overrides           TEXT NOT NULL CHECK (json_valid(Overrides)),
    UNIQUE (DefinitionVersionId, NodeOrder),
    UNIQUE (DefinitionVersionId, ComputerName)
) STRICT;

CREATE TRIGGER Node_NoUpdate BEFORE UPDATE ON Node
BEGIN
    SELECT RAISE(ABORT, 'Node rows belong to an immutable definition version.');
END;

CREATE TRIGGER Node_NoDelete BEFORE DELETE ON Node
BEGIN
    SELECT RAISE(ABORT, 'Node rows belong to an immutable definition version.');
END;

CREATE TABLE Step (
    Id         TEXT NOT NULL PRIMARY KEY,
    Name       TEXT NOT NULL COLLATE NOCASE UNIQUE,
    OwnerTeam  TEXT NOT NULL,
    IsBuiltIn  INTEGER NOT NULL CHECK (IsBuiltIn IN (0, 1))
) STRICT;

CREATE TABLE StepVersion (
    Id      TEXT NOT NULL PRIMARY KEY,
    StepId  TEXT NOT NULL REFERENCES Step (Id),
    Version TEXT NOT NULL,
    Phase   TEXT NOT NULL,
    Hash    TEXT NOT NULL,
    UNIQUE (StepId, Version)
) STRICT;

CREATE TABLE StepSelection (
    DefinitionVersionId TEXT NOT NULL REFERENCES DefinitionVersion (Id),
    StepVersionId       TEXT NOT NULL REFERENCES StepVersion (Id),
    Hash                TEXT NOT NULL,
    PRIMARY KEY (DefinitionVersionId, StepVersionId)
) STRICT;

CREATE TABLE Package (
    Id                  TEXT NOT NULL PRIMARY KEY,
    DefinitionVersionId TEXT NOT NULL REFERENCES DefinitionVersion (Id),
    ContentHash         TEXT NOT NULL,
    GeneratorVersion    TEXT NOT NULL,
    FilePath            TEXT NOT NULL,
    CreatedAt           TEXT NOT NULL,
    CreatedBy           TEXT NOT NULL
) STRICT;

CREATE INDEX IX_CustomerRole_CustomerId ON CustomerRole (CustomerId);
CREATE INDEX IX_InstallDefinition_CustomerId ON InstallDefinition (CustomerId);
CREATE INDEX IX_DefinitionVersion_DefinitionId ON DefinitionVersion (DefinitionId);
CREATE INDEX IX_Package_DefinitionVersionId ON Package (DefinitionVersionId);
