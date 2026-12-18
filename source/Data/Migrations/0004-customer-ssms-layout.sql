-- WP9: every customer keeps the offline SSMS layout on its own share; the
-- install files never leave the customer network. Generate writes this path
-- into the package of a definition that installs SSMS.

ALTER TABLE Customer ADD COLUMN SsmsLayoutPath TEXT;
