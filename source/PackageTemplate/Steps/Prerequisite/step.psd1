@{
    Name           = 'Prerequisite'
    Version        = '1.3.0'
    Owner          = 'SQL Install Wizard'
    OwnerTeam      = 'SQL'
    Description    = 'Checks the operating system build, the drives of the SQL Server paths, free space on C:, that no other program uses the TCP port, that every chosen optional tool has a source the run host can read, that a chosen SSMS has a current layout and trusted Microsoft roots, and restarts the node when a restart is pending.'
    Phase          = 'PreInstall'
    Order          = 10
    Scope          = 'EveryNode'
    Topologies     = @('Standalone')
    RequiresReboot = $false
    Idempotent     = $true
    ExecutionModes = @('Execute')
}