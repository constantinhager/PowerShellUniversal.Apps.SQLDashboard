-- WP13 (phase 2 plan P38 to P41): a saved definition version pins its custom
-- step versions together with the mode and the parameter values the author
-- chose in wizard step 9. Like the version itself the rows never change.
-- SQLite cannot add a CHECK constraint, so the table is rebuilt with its rows.

CREATE TABLE StepSelection_New (
    DefinitionVersionId TEXT NOT NULL REFERENCES DefinitionVersion (Id),
    StepVersionId       TEXT NOT NULL REFERENCES StepVersion (Id),
    Hash                TEXT NOT NULL,
    Mode                TEXT NOT NULL DEFAULT 'Execute' CHECK (Mode IN ('Execute', 'Verify', 'Handoff')),
    Parameters          TEXT NOT NULL DEFAULT '{}' CHECK (json_valid(Parameters) AND json_type(Parameters) = 'object'),
    PRIMARY KEY (DefinitionVersionId, StepVersionId)
) STRICT;

INSERT INTO StepSelection_New (DefinitionVersionId, StepVersionId, Hash)
SELECT DefinitionVersionId, StepVersionId, Hash FROM StepSelection;

DROP TABLE StepSelection;
ALTER TABLE StepSelection_New RENAME TO StepSelection;
CREATE INDEX IX_StepSelection_StepVersionId ON StepSelection (StepVersionId);

-- Spec rule W4: what a saved version pins is never changed or removed.
CREATE TRIGGER StepSelection_NoUpdate BEFORE UPDATE ON StepSelection
BEGIN
    SELECT RAISE(ABORT, 'StepSelection rows are immutable.');
END;

CREATE TRIGGER StepSelection_NoDelete BEFORE DELETE ON StepSelection
BEGIN
    SELECT RAISE(ABORT, 'StepSelection rows are immutable.');
END;
