-- Plan P15: a customer is never deleted, only deactivated. A deactivated
-- customer keeps its data, and its PSU roles are removed; reactivating it
-- clears both columns and recreates the roles.

ALTER TABLE Customer ADD COLUMN DeactivatedAt TEXT;
ALTER TABLE Customer ADD COLUMN DeactivatedBy TEXT;
