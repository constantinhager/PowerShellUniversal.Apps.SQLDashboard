@{
    Name           = 'Spn'
    Version        = '1.0.0'
    Owner          = 'SQL Install Wizard'
    OwnerTeam      = 'SQL'
    Description    = 'Registers the missing service principal names, or reports them for the AD team when the run identity lacks the rights.'
    Phase          = 'PostInstall'
    Order          = 30
    Scope          = 'EveryNode'
    Topologies     = @('Standalone')
    RequiresReboot = $false
    Idempotent     = $true
    ExecutionModes = @('Execute')
}