-- WP10 (phase 2 plan P33): each customer defines its own profile layers, such
-- as Environment, Application, or Site, in merge order. A definition picks at
-- most one profile per layer, and every layer offers every setting. The media
-- mode becomes the ordinary setting mediaMode.
--
-- Existing data moves over: the environment profiles of a customer become the
-- layer Environment (position 1), its site profiles the layer Site (position
-- 2). A site name used under two environments gets the environment's name
-- appended. A definition keeps its site and that site's environment.
-- EnvironmentProfile, SiteProfile, and InstallDefinition.SiteProfileId stay
-- in place, unused, because SQLite cannot drop a column that a foreign key
-- uses without rebuilding the tables that reference InstallDefinition.

CREATE TABLE ProfileLayer (
    Id         TEXT NOT NULL PRIMARY KEY,
    CustomerId TEXT NOT NULL REFERENCES Customer (Id),
    Name       TEXT NOT NULL COLLATE NOCASE,
    Position   INTEGER NOT NULL CHECK (Position > 0),
    UNIQUE (CustomerId, Name)
) STRICT;

CREATE TABLE Profile (
    Id        TEXT NOT NULL PRIMARY KEY,
    LayerId   TEXT NOT NULL REFERENCES ProfileLayer (Id),
    Name      TEXT NOT NULL COLLATE NOCASE,
    Settings  TEXT NOT NULL CHECK (json_valid(Settings)),
    UpdatedAt TEXT,
    UpdatedBy TEXT,
    UNIQUE (LayerId, Name)
) STRICT;

CREATE TABLE DefinitionProfile (
    DefinitionId TEXT NOT NULL REFERENCES InstallDefinition (Id),
    LayerId      TEXT NOT NULL REFERENCES ProfileLayer (Id),
    ProfileId    TEXT NOT NULL REFERENCES Profile (Id),
    PRIMARY KEY (DefinitionId, LayerId)
) STRICT;

CREATE INDEX IX_Profile_LayerId ON Profile (LayerId);
CREATE INDEX IX_DefinitionProfile_ProfileId ON DefinitionProfile (ProfileId);

INSERT INTO ProfileLayer (Id, CustomerId, Name, Position)
SELECT lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) || '-4' || substr(hex(randomblob(2)), 2) || '-' || substr('89ab', 1 + (abs(random()) % 4), 1) || substr(hex(randomblob(2)), 2) || '-' || hex(randomblob(6))), CustomerId, 'Environment', 1
FROM EnvironmentProfile
GROUP BY CustomerId;

INSERT INTO ProfileLayer (Id, CustomerId, Name, Position)
SELECT lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) || '-4' || substr(hex(randomblob(2)), 2) || '-' || substr('89ab', 1 + (abs(random()) % 4), 1) || substr(hex(randomblob(2)), 2) || '-' || hex(randomblob(6))), e.CustomerId, 'Site', 2
FROM SiteProfile s
JOIN EnvironmentProfile e ON e.Id = s.EnvironmentProfileId
GROUP BY e.CustomerId;

INSERT INTO Profile (Id, LayerId, Name, Settings, UpdatedAt, UpdatedBy)
SELECT e.Id, l.Id, e.Name,
       CASE WHEN e.MediaMode = 'CredSsp' THEN json_set(e.Settings, '$.mediaMode', 'CredSsp') ELSE e.Settings END,
       e.UpdatedAt, e.UpdatedBy
FROM EnvironmentProfile e
JOIN ProfileLayer l ON l.CustomerId = e.CustomerId AND l.Name = 'Environment';

INSERT INTO Profile (Id, LayerId, Name, Settings, UpdatedAt, UpdatedBy)
SELECT s.Id, l.Id,
       CASE
           WHEN (SELECT COUNT(*)
                 FROM SiteProfile s2
                 JOIN EnvironmentProfile e2 ON e2.Id = s2.EnvironmentProfileId
                 WHERE e2.CustomerId = e.CustomerId AND s2.Name = s.Name) > 1
           THEN s.Name || '-' || e.Name
           ELSE s.Name
       END,
       s.Settings, s.UpdatedAt, s.UpdatedBy
FROM SiteProfile s
JOIN EnvironmentProfile e ON e.Id = s.EnvironmentProfileId
JOIN ProfileLayer l ON l.CustomerId = e.CustomerId AND l.Name = 'Site';

INSERT INTO DefinitionProfile (DefinitionId, LayerId, ProfileId)
SELECT d.Id, l.Id, e.Id
FROM InstallDefinition d
JOIN SiteProfile s ON s.Id = d.SiteProfileId
JOIN EnvironmentProfile e ON e.Id = s.EnvironmentProfileId
JOIN ProfileLayer l ON l.CustomerId = e.CustomerId AND l.Name = 'Environment';

INSERT INTO DefinitionProfile (DefinitionId, LayerId, ProfileId)
SELECT d.Id, l.Id, s.Id
FROM InstallDefinition d
JOIN SiteProfile s ON s.Id = d.SiteProfileId
JOIN EnvironmentProfile e ON e.Id = s.EnvironmentProfileId
JOIN ProfileLayer l ON l.CustomerId = e.CustomerId AND l.Name = 'Site';