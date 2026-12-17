@{
    Name           = 'Prerequisite'
    Version        = '1.1.0'
    Owner          = 'SQL Install Wizard'
    OwnerTeam      = 'SQL'
    Description    = 'Checks the operating system build, the drives of the SQL Server paths, free space on C:, that no other program uses the TCP port, and restarts the node when a restart is pending.'
    Phase          = 'PreInstall'
    Order          = 10
    Scope          = 'EveryNode'
    Topologies     = @('Standalone')
    RequiresReboot = $false
    Idempotent     = $true
    ExecutionModes = @('Execute')
}