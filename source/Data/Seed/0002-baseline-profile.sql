-- The single baseline profile row. Its settings are filled in by an
-- administrator; WP3 defines their content.

INSERT INTO BaselineProfile (Id, Settings, UpdatedAt, UpdatedBy) VALUES
    (1, '{}', '2026-12-13T00:00:00.0000000Z', 'seed')
ON CONFLICT (Id) DO NOTHING;
