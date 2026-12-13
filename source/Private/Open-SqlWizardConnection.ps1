function Open-SqlWizardConnection {
    <#
    .SYNOPSIS
        Opens a SQLite connection to the wizard database with the required settings.

    .DESCRIPTION
        Loads the bundled SQLite library, creates the database folder if needed,
        and opens a connection with pooling off, WAL journal mode, a busy timeout
        of 5 seconds, and foreign keys on. Pooling stays off because pooled
        connections keep the file locked after Dispose. The caller owns the
        connection and must dispose it; open one connection per call.

    .PARAMETER DatabasePath
        Full path of the SQLite database file. The file is created when it does
        not exist yet.

    .EXAMPLE
        $connection = Open-SqlWizardConnection -DatabasePath $context.DatabasePath
        try { Invoke-SqlWizardQuery -Connection $connection -CommandText 'SELECT 1;' -As Scalar } finally { $connection.Dispose() }

        Opens a connection, runs a query, and disposes the connection.

    .OUTPUTS
        Microsoft.Data.Sqlite.SqliteConnection
    #>
    [CmdletBinding()]
    [OutputType('Microsoft.Data.Sqlite.SqliteConnection')]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $DatabasePath
    )

    Import-SqliteLibrary

    $databaseFolder = Split-Path -Path $DatabasePath -Parent
    if ($databaseFolder -and -not (Test-Path -LiteralPath $databaseFolder)) {
        $null = New-Item -Path $databaseFolder -ItemType Directory -Force
    }

    $connectionStringBuilder = [Microsoft.Data.Sqlite.SqliteConnectionStringBuilder]::new()
    $connectionStringBuilder.DataSource = $DatabasePath
    $connectionStringBuilder.Pooling = $false

    $connection = [Microsoft.Data.Sqlite.SqliteConnection]::new($connectionStringBuilder.ConnectionString)
    try {
        $connection.Open()
        $command = $connection.CreateCommand()
        try {
            $command.CommandText = 'PRAGMA journal_mode = WAL; PRAGMA busy_timeout = 5000; PRAGMA foreign_keys = ON;'
            $null = $command.ExecuteNonQuery()
        }
        finally {
            $command.Dispose()
        }
    }
    catch {
        $connection.Dispose()
        throw
    }

    Write-Output -InputObject $connection
}
