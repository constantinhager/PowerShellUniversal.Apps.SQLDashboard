-- WP10 slice 3 (phase 2 plan P33): a saved definition version keeps the
-- baseline and the settings of its chosen profiles as they were when it was
-- saved, so the same version always gives the same package (spec rule W4).
-- Later profile changes reach a definition only through a new version.
--
-- Layers holds {"baseline": {...}, "profiles": [{"layerId", "layerName",
-- "profileId", "profileName", "settings"}]} in layer order. Versions saved
-- before this migration get the baseline and the profiles their definition
-- uses now, which is what their packages were built from until now. The
-- trigger that keeps versions unchanged is lifted for that one update only.

DROP TRIGGER DefinitionVersion_NoUpdate;

ALTER TABLE DefinitionVersion ADD COLUMN Layers TEXT NOT NULL DEFAULT '{"baseline":{},"profiles":[]}' CHECK (json_valid(Layers));

UPDATE DefinitionVersion
SET Layers = json_object(
    'baseline', json(COALESCE((SELECT Settings FROM BaselineProfile WHERE Id = 1), '{}')),
    'profiles', json((
        SELECT COALESCE(json_group_array(json(Item)), '[]')
        FROM (
            SELECT json_object('layerId', l.Id, 'layerName', l.Name, 'profileId', p.Id, 'profileName', p.Name, 'settings', json(p.Settings)) AS Item
            FROM DefinitionProfile dp
            JOIN ProfileLayer l ON l.Id = dp.LayerId
            JOIN Profile p ON p.Id = dp.ProfileId
            WHERE dp.DefinitionId = DefinitionVersion.DefinitionId
            ORDER BY l.Position
        )
    ))
);

-- Spec rule W4: a saved definition version is never changed or removed.
CREATE TRIGGER DefinitionVersion_NoUpdate BEFORE UPDATE ON DefinitionVersion
BEGIN
    SELECT RAISE(ABORT, 'DefinitionVersion rows are immutable.');
END;
