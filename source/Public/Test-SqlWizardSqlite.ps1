function Test-SqlWizardSqlite {
    <#
    .SYNOPSIS
        Spike S1: writes and reads a row in a SQLite database and reports the runtime.

    .DESCRIPTION
        Loads the bundled SQLite library, opens the database in WAL mode, creates
        a SpikeRun table if needed, inserts one row with parameters, and reads
        the row count back. The result names the PowerShell version, the .NET
        runtime, the process, the SQLite version, and every SQLite assembly
        loaded in the process with its location, so a clash with other copies
        shows up. This function exists for spike S1 only.

    .PARAMETER DatabasePath
        Full path of the SQLite database file to create or open. The folder is
        created when it does not exist.

    .EXAMPLE
        Test-SqlWizardSqlite -DatabasePath 'C:\ProgramData\SqlInstallWizard\spike-s1.db'

        Writes one row into the spike database and returns the diagnostic result.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $DatabasePath = (Join-Path -Path $env:ProgramData -ChildPath 'SqlInstallWizard\spike-s1.db')
    )

    Import-SqliteLibrary

    $databaseFolder = Split-Path -Path $DatabasePath -Parent
    if (-not (Test-Path -LiteralPath $databaseFolder)) {
        $null = New-Item -Path $databaseFolder -ItemType Directory -Force
    }

    $connectionStringBuilder = [Microsoft.Data.Sqlite.SqliteConnectionStringBuilder]::new()
    $connectionStringBuilder.DataSource = $DatabasePath
    # Pooled connections keep the file open after Dispose, which blocks moving or deleting it.
    $connectionStringBuilder.Pooling = $false
    $connection = [Microsoft.Data.Sqlite.SqliteConnection]::new($connectionStringBuilder.ConnectionString)

    try {
        $connection.Open()

        $command = $connection.CreateCommand()
        $command.CommandText = 'PRAGMA journal_mode = WAL;'
        $journalMode = $command.ExecuteScalar()

        $command.CommandText = 'CREATE TABLE IF NOT EXISTS SpikeRun (Id INTEGER PRIMARY KEY, RunAt TEXT NOT NULL, ProcessId INTEGER NOT NULL);'
        $null = $command.ExecuteNonQuery()

        $command.CommandText = 'INSERT INTO SpikeRun (RunAt, ProcessId) VALUES ($runAt, $processId);'
        $null = $command.Parameters.AddWithValue('$runAt', [datetime]::UtcNow.ToString('o'))
        $null = $command.Parameters.AddWithValue('$processId', $PID)
        $null = $command.ExecuteNonQuery()
        $command.Parameters.Clear()

        $command.CommandText = 'SELECT COUNT(*) FROM SpikeRun;'
        $rowCount = [int]$command.ExecuteScalar()

        $command.CommandText = 'SELECT sqlite_version();'
        $sqliteVersion = $command.ExecuteScalar()
    }
    finally {
        $connection.Dispose()
    }

    $sqliteAssemblies = [System.AppDomain]::CurrentDomain.GetAssemblies() |
        Where-Object -FilterScript { $_.GetName().Name -match 'sqlite' } |
        ForEach-Object -Process { '{0} {1} ({2})' -f $_.GetName().Name, $_.GetName().Version, $_.Location }

    [pscustomobject]@{
        PowerShellVersion = $PSVersionTable.PSVersion.ToString()
        Runtime           = [System.Runtime.InteropServices.RuntimeInformation]::FrameworkDescription
        ProcessPath       = [System.Environment]::ProcessPath
        ProcessId         = $PID
        SqliteVersion     = $sqliteVersion
        JournalMode       = $journalMode
        RowCount          = $rowCount
        DatabasePath      = $DatabasePath
        SqliteAssemblies  = $sqliteAssemblies
    }
}
