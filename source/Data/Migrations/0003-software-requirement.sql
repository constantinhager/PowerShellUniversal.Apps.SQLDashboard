-- WP9: software versions an administrator requires on the Software page.
-- Generate records the required version in the package, so a package keeps
-- its version. One row per product; only SSMS so far.

CREATE TABLE SoftwareRequirement (
    Name      TEXT NOT NULL PRIMARY KEY CHECK (Name IN ('SSMS')),
    Version   TEXT NOT NULL,
    ChangedAt TEXT NOT NULL,
    ChangedBy TEXT NOT NULL
) STRICT;
