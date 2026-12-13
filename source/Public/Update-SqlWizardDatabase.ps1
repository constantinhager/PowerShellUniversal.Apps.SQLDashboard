function Update-SqlWizardDatabase {
    <#
    .SYNOPSIS
        Creates or migrates the SQL Server install wizard database.

    .DESCRIPTION
        Applies every migration under Data\Migrations of the module that the
        database does not have yet, in file name order, each in its own
        transaction, and records it with its SHA-256 hash in the SchemaVersion
        table. Then it runs the seed files under Data\Seed, which insert missing
        rows only. A second run changes nothing. The function stops when an
        applied migration file has changed, or when the database holds a
        migration this module version does not know, which means a newer module
        version created it.

    .PARAMETER DatabasePath
        Full path of the SQLite database.         Defaults to the setting
                SqlInstallWizard.Database.Path, %ProgramData%\SqlInstallWizard\wizard.db. The file is created when it
        does not exist.

    .EXAMPLE
        Update-SqlWizardDatabase

        Creates or migrates the database at the default path.

    .EXAMPLE
        Update-SqlWizardDatabase -DatabasePath 'D:\SqlInstallWizard\wizard.db' -WhatIf

        Lists the migrations that would run, without changing the database.

    .OUTPUTS
        System.Management.Automation.PSCustomObject

        The database path, the migrations applied by this run, the number of
        seed rows inserted, and the latest migration in the database.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $DatabasePath = (Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path')
    )

    $dataPath = Join-Path -Path $MyInvocation.MyCommand.Module.ModuleBase -ChildPath 'Data'
    $migrationFiles = @(Get-ChildItem -Path (Join-Path -Path $dataPath -ChildPath 'Migrations') -Filter '*.sql' -File | Sort-Object -Property Name)
    $seedFiles = @(Get-ChildItem -Path (Join-Path -Path $dataPath -ChildPath 'Seed') -Filter '*.sql' -File | Sort-Object -Property Name)

    $readSqlFile = {
        param ($File)
        # Line endings are normalized, so a checkout with CRLF has the same hash.
        $text = [System.IO.File]::ReadAllText($File.FullName).Replace("`r`n", "`n")
        [pscustomobject]@{
            Text = $text
            Hash = [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($text)))
        }
    }

    $connection = Open-SqlWizardConnection -DatabasePath $DatabasePath
    try {
        $schemaVersionExists = Invoke-SqlWizardQuery -Connection $connection -As Scalar -CommandText "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = 'SchemaVersion';"

        $appliedHashes = @{}
        if ($schemaVersionExists) {
            foreach ($row in Invoke-SqlWizardQuery -Connection $connection -CommandText 'SELECT Name, Hash FROM SchemaVersion;') {
                $appliedHashes[$row.Name] = $row.Hash
            }
        }

        $unknownMigrations = $appliedHashes.Keys | Where-Object -FilterScript { $_ -notin $migrationFiles.Name }
        if ($unknownMigrations) {
            throw "The database '$DatabasePath' has migrations this module version does not know: $(($unknownMigrations | Sort-Object) -join ', '). Install the module version that created them."
        }

        $appliedNow = [System.Collections.Generic.List[string]]::new()
        foreach ($migrationFile in $migrationFiles) {
            $migration = & $readSqlFile $migrationFile

            if ($appliedHashes.ContainsKey($migrationFile.Name)) {
                if ($appliedHashes[$migrationFile.Name] -ne $migration.Hash) {
                    throw "Migration '$($migrationFile.Name)' changed after it was applied to '$DatabasePath'. Add a new migration instead of editing an applied one."
                }
                continue
            }

            if (-not $PSCmdlet.ShouldProcess($DatabasePath, "Apply migration $($migrationFile.Name)")) {
                continue
            }

            $transaction = $connection.BeginTransaction()
            try {
                $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -CommandText 'CREATE TABLE IF NOT EXISTS SchemaVersion (Name TEXT NOT NULL PRIMARY KEY, Hash TEXT NOT NULL, AppliedAt TEXT NOT NULL) STRICT;'
                $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -CommandText $migration.Text
                $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -CommandText 'INSERT INTO SchemaVersion (Name, Hash, AppliedAt) VALUES ($Name, $Hash, $AppliedAt);' -Parameter @{
                    Name      = $migrationFile.Name
                    Hash      = $migration.Hash
                    AppliedAt = [datetime]::UtcNow.ToString('o')
                }
                $transaction.Commit()
            }
            catch {
                $transaction.Rollback()
                throw
            }
            finally {
                $transaction.Dispose()
            }

            $appliedNow.Add($migrationFile.Name)
            Write-PSFMessage -Level Verbose -Message "Applied migration $($migrationFile.Name) to $DatabasePath." -Tag 'Database', 'Audit' -Data @{ Migration = $migrationFile.Name; DatabasePath = $DatabasePath }
        }

        $seedRowsInserted = 0
        if ($seedFiles -and ($schemaVersionExists -or $appliedNow.Count -gt 0) -and $PSCmdlet.ShouldProcess($DatabasePath, 'Insert missing seed rows')) {
            $transaction = $connection.BeginTransaction()
            try {
                foreach ($seedFile in $seedFiles) {
                    $seed = & $readSqlFile $seedFile
                    $seedRowsInserted += Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -CommandText $seed.Text
                }
                $transaction.Commit()
            }
            catch {
                $transaction.Rollback()
                throw
            }
            finally {
                $transaction.Dispose()
            }
        }

        [pscustomobject]@{
            PSTypeName        = 'SqlWizard.DatabaseUpdate'
            DatabasePath      = $DatabasePath
            AppliedMigrations = [string[]]$appliedNow.ToArray()
            SeedRowsInserted  = $seedRowsInserted
            SchemaVersion     = if ($schemaVersionExists -or $appliedNow.Count -gt 0) { Invoke-SqlWizardQuery -Connection $connection -As Scalar -CommandText 'SELECT MAX(Name) FROM SchemaVersion;' } else { $null }
        }
    }
    finally {
        $connection.Dispose()
    }
}
