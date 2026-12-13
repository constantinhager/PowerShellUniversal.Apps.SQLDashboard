@{
    Name           = 'Instance'
    Version        = '1.0.0'
    Owner          = 'SQL Install Wizard'
    OwnerTeam      = 'SQL'
    Description    = 'Installs the SQL Server instance with the update, the service accounts, the paths, the port, and the TempDB files.'
    Phase          = 'Install'
    Order          = 10
    Scope          = 'EveryNode'
    Topologies     = @('Standalone')
    RequiresReboot = $false
    Idempotent     = $true
    ExecutionModes = @('Execute')
}