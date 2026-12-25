-- WP12 (phase 2 plan P18, P19, P35 to P37): the step library.
-- The phase 1 tables Step, StepVersion, and StepSelection were never written
-- and allowed each step name only once across all modules; they are replaced.
--
-- StepSource: where an administrator imports step modules from: a
-- PSResourceGet repository registered for the PSU service account, a folder,
-- or the sample module that ships with the app (BuiltIn).
-- StepModuleVersion: one imported version of a step module, cached under
-- SqlInstallWizard.Step.CachePath\<Module>\<Version> and never changed (P19).
-- Status: Imported, Deprecated (a newer version was imported), or Retired.
-- StepVersion: one step of an imported module version, with its manifest.
-- CustomerStep: the state of a step version for one customer; a customer
-- without a row has the step off (P36).
-- StepSelection: the step versions a saved definition version pins (WP13).

DROP TABLE StepSelection;
DROP TABLE StepVersion;
DROP TABLE Step;

CREATE TABLE StepSource (
    Id        TEXT NOT NULL PRIMARY KEY,
    Name      TEXT NOT NULL COLLATE NOCASE UNIQUE,
    Kind      TEXT NOT NULL CHECK (Kind IN ('Repository', 'Folder', 'BuiltIn')),
    Location  TEXT NOT NULL,
    CreatedAt TEXT NOT NULL,
    CreatedBy TEXT NOT NULL
) STRICT;

CREATE TABLE StepModuleVersion (
    Id         TEXT NOT NULL PRIMARY KEY,
    ModuleName TEXT NOT NULL COLLATE NOCASE,
    Version    TEXT NOT NULL,
    SourceId   TEXT NOT NULL REFERENCES StepSource (Id),
    Hash       TEXT NOT NULL,
    Status     TEXT NOT NULL CHECK (Status IN ('Imported', 'Deprecated', 'Retired')),
    ImportedAt TEXT NOT NULL,
    ImportedBy TEXT NOT NULL,
    UNIQUE (ModuleName, Version)
) STRICT;

CREATE TABLE StepVersion (
    Id              TEXT NOT NULL PRIMARY KEY,
    ModuleVersionId TEXT NOT NULL REFERENCES StepModuleVersion (Id),
    Name            TEXT NOT NULL COLLATE NOCASE,
    Version         TEXT NOT NULL,
    Phase           TEXT NOT NULL,
    OrderNumber     INTEGER NOT NULL,
    Scope           TEXT NOT NULL,
    OwnerTeam       TEXT NOT NULL,
    Manifest        TEXT NOT NULL CHECK (json_valid(Manifest)),
    Hash            TEXT NOT NULL,
    UNIQUE (ModuleVersionId, Name)
) STRICT;

CREATE TABLE CustomerStep (
    CustomerId    TEXT NOT NULL REFERENCES Customer (Id),
    StepVersionId TEXT NOT NULL REFERENCES StepVersion (Id),
    State         TEXT NOT NULL CHECK (State IN ('Enabled', 'Deprecated', 'Retired')),
    ChangedAt     TEXT NOT NULL,
    ChangedBy     TEXT NOT NULL,
    PRIMARY KEY (CustomerId, StepVersionId)
) STRICT;

CREATE TABLE StepSelection (
    DefinitionVersionId TEXT NOT NULL REFERENCES DefinitionVersion (Id),
    StepVersionId       TEXT NOT NULL REFERENCES StepVersion (Id),
    Hash                TEXT NOT NULL,
    PRIMARY KEY (DefinitionVersionId, StepVersionId)
) STRICT;

CREATE INDEX IX_StepVersion_ModuleVersionId ON StepVersion (ModuleVersionId);
CREATE INDEX IX_CustomerStep_StepVersionId ON CustomerStep (StepVersionId);
CREATE INDEX IX_StepSelection_StepVersionId ON StepSelection (StepVersionId);

-- A cached version is never changed (P19): its hash and identity stay.
CREATE TRIGGER StepModuleVersion_Immutable BEFORE UPDATE OF ModuleName, Version, SourceId, Hash ON StepModuleVersion
BEGIN
    SELECT RAISE(ABORT, 'An imported step module version is never changed, only deprecated or retired.');
END;

CREATE TRIGGER StepVersion_Immutable BEFORE UPDATE ON StepVersion
BEGIN
    SELECT RAISE(ABORT, 'An imported step version is never changed.');
END;
