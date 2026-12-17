@{
    Name           = 'Spn'
    Version        = '1.1.0'
    Owner          = 'SQL Install Wizard'
    OwnerTeam      = 'SQL'
    Description    = 'Registers the missing service principal names, or reports them for the AD team, with the account that already holds one, when they cannot be registered.'
    Phase          = 'PostInstall'
    Order          = 30
    Scope          = 'EveryNode'
    Topologies     = @('Standalone')
    RequiresReboot = $false
    Idempotent     = $true
    ExecutionModes = @('Execute')
}