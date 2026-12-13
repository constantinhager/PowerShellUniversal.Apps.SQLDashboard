@{
    Name           = 'ServiceRestart'
    Version        = '1.0.0'
    Owner          = 'SQL Install Wizard'
    OwnerTeam      = 'SQL'
    Description    = 'Restarts the SQL Server services when an earlier step changed a setting that needs a restart.'
    Phase          = 'PostInstall'
    Order          = 90
    Scope          = 'EveryNode'
    Topologies     = @('Standalone')
    RequiresReboot = $false
    Idempotent     = $true
    ExecutionModes = @('Execute')
}