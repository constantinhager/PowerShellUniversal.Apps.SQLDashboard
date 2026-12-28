-- WP17 slice 1 (spec Node inventory, phase 2 plan P25, P55, P56): the node
-- inventories PSU accepted from the upload dialog.
--
-- Every package run writes a signed inventory file of its nodes. PSU checks
-- it like a check result (V3) and keeps each accepted file with its nonce in
-- InventoryUpload, so the same file is refused when it comes again. Each node
-- of the file becomes a row of NodeInventory with what the run found there,
-- as JSON (names and versions only, V4). The newest row per customer and node
-- is the node's current inventory; earlier rows are its history. A node whose
-- stored inventory is newer than the file keeps it: the file adds no row.

CREATE TABLE InventoryUpload (
    Id           TEXT NOT NULL PRIMARY KEY,
    Nonce        TEXT NOT NULL UNIQUE,
    CustomerId   TEXT NOT NULL REFERENCES Customer (Id),
    DefinitionId TEXT NOT NULL REFERENCES InstallDefinition (Id),
    PackageId    TEXT NOT NULL REFERENCES Package (Id),
    KeyId        TEXT NOT NULL REFERENCES SigningKey (KeyId),
    Collector    TEXT NOT NULL,
    CollectedAt  TEXT NOT NULL,
    UploadedAt   TEXT NOT NULL,
    UploadedBy   TEXT NOT NULL,
    FileName     TEXT NOT NULL,
    NodeCount    INTEGER NOT NULL CHECK (NodeCount >= 0),
    StoredCount  INTEGER NOT NULL CHECK (StoredCount >= 0)
) STRICT;

CREATE TABLE NodeInventory (
    Id           TEXT NOT NULL PRIMARY KEY,
    CustomerId   TEXT NOT NULL REFERENCES Customer (Id),
    ComputerName TEXT NOT NULL COLLATE NOCASE,
    UploadId     TEXT NOT NULL REFERENCES InventoryUpload (Id),
    PackageId    TEXT NOT NULL REFERENCES Package (Id),
    CollectedAt  TEXT NOT NULL,
    Data         TEXT NOT NULL CHECK (json_valid(Data))
) STRICT;

CREATE INDEX IX_InventoryUpload_CustomerId ON InventoryUpload (CustomerId, CollectedAt);
CREATE INDEX IX_NodeInventory_Node ON NodeInventory (CustomerId, ComputerName, CollectedAt);
