@{
    Name           = 'ErrorLog'
    Version        = '1.0.0'
    Owner          = 'SQL Install Wizard'
    OwnerTeam      = 'SQL'
    Description    = 'Sets the number of error log files.'
    Phase          = 'PostInstall'
    Order          = 50
    Scope          = 'EveryNode'
    Topologies     = @('Standalone')
    RequiresReboot = $false
    Idempotent     = $true
    ExecutionModes = @('Execute')
}