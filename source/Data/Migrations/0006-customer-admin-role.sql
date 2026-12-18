-- WP10 (phase 2 plan P30): the optional role <Customer>-Admin holds the
-- permission Admin, which changes the customer's own profiles. SQLite cannot
-- change a CHECK constraint, so the table is rebuilt with its rows and index.

CREATE TABLE CustomerRole_New (
    Id            TEXT NOT NULL PRIMARY KEY,
    CustomerId    TEXT NOT NULL REFERENCES Customer (Id),
    RoleName      TEXT NOT NULL COLLATE NOCASE UNIQUE,
    Permission    TEXT NOT NULL CHECK (Permission IN ('Read', 'Author', 'Admin')),
    IdentityGroup TEXT NOT NULL
) STRICT;

INSERT INTO CustomerRole_New (Id, CustomerId, RoleName, Permission, IdentityGroup)
SELECT Id, CustomerId, RoleName, Permission, IdentityGroup FROM CustomerRole;

DROP TABLE CustomerRole;
ALTER TABLE CustomerRole_New RENAME TO CustomerRole;
CREATE INDEX IX_CustomerRole_CustomerId ON CustomerRole (CustomerId);