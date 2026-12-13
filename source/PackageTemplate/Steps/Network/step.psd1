@{
    Name           = 'Network'
    Version        = '1.0.0'
    Owner          = 'SQL Install Wizard'
    OwnerTeam      = 'SQL'
    Description    = 'Sets the static TCP port and opens the Windows firewall for the engine.'
    Phase          = 'PostInstall'
    Order          = 10
    Scope          = 'EveryNode'
    Topologies     = @('Standalone')
    RequiresReboot = $false
    Idempotent     = $true
    ExecutionModes = @('Execute')
}