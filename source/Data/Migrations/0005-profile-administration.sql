-- WP10 (phase 2 plan P16): administrators create and change environment and
-- site profiles on the profiles page; record who changed a profile last.
-- Profiles created before this migration keep empty values.

ALTER TABLE EnvironmentProfile ADD COLUMN UpdatedAt TEXT;
ALTER TABLE EnvironmentProfile ADD COLUMN UpdatedBy TEXT;
ALTER TABLE SiteProfile ADD COLUMN UpdatedAt TEXT;
ALTER TABLE SiteProfile ADD COLUMN UpdatedBy TEXT;