-- WP14 (phase 2 plan P42, P43): the owner teams of a customer, for example AD
-- or Network, as names. SQL is always there and not stored: it runs the
-- package. WP15 adds the PSU role <Customer>-OwnerTeam-<Team> per team.
-- Every profile may set an execution mode per owner team, as a JSON object
-- of team name and mode: {"AD": "Handoff", "Network": "Verify"}.

CREATE TABLE OwnerTeam (
    Id         TEXT NOT NULL PRIMARY KEY,
    CustomerId TEXT NOT NULL REFERENCES Customer (Id),
    Name       TEXT NOT NULL COLLATE NOCASE,
    CreatedAt  TEXT NOT NULL,
    CreatedBy  TEXT NOT NULL,
    UNIQUE (CustomerId, Name)
) STRICT;

ALTER TABLE Profile ADD COLUMN ExecutionModes TEXT NOT NULL DEFAULT '{}' CHECK (json_valid(ExecutionModes) AND json_type(ExecutionModes) = 'object');
