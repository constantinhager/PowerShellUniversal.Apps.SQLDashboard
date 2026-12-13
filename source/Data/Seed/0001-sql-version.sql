-- SQL Server versions within Microsoft extended support. ExtendedEnd is the
-- last supported day in Pacific Time, from learn.microsoft.com/lifecycle
-- (checked 2026-12-13). DbatoolsSupported reflects the ValidateSet of
-- Install-DbaInstance -Version in dbatools 2.9.3.
-- Seed files run on every database update: rows that exist are left alone,
-- so a date correction needs a migration, not an edit here.

INSERT INTO SqlVersion (Version, Name, ExtendedEnd, DbatoolsSupported) VALUES
    ('2017', 'SQL Server 2017', '2027-10-12', 1),
    ('2019', 'SQL Server 2019', '2030-01-08', 1),
    ('2022', 'SQL Server 2022', '2033-01-11', 1),
    ('2025', 'SQL Server 2025', '2036-01-06', 1)
ON CONFLICT (Version) DO NOTHING;
