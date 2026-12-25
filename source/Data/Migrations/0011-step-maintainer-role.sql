-- WP12 (phase 2 plan P35): the optional role <Customer>-StepMaintainer holds
-- the permission StepMaintainer, which enables, deprecates, and retires step
-- versions for the customer and reads it. SQLite cannot change a CHECK
-- constraint, so the table is rebuilt with its rows and index.

CREATE TABLE CustomerRole_New (
    Id            TEXT NOT NULL PRIMARY KEY,
    CustomerId    TEXT NOT NULL REFERENCES Customer (Id),
    RoleName      TEXT NOT NULL COLLATE NOCASE UNIQUE,
    Permission    TEXT NOT NULL CHECK (Permission IN ('Read', 'Author', 'Admin', 'StepMaintainer')),
    IdentityGroup TEXT NOT NULL
) STRICT;

INSERT INTO CustomerRole_New (Id, CustomerId, RoleName, Permission, IdentityGroup)
SELECT Id, CustomerId, RoleName, Permission, IdentityGroup FROM CustomerRole;

DROP TABLE CustomerRole;
ALTER TABLE CustomerRole_New RENAME TO CustomerRole;
CREATE INDEX IX_CustomerRole_CustomerId ON CustomerRole (CustomerId);
