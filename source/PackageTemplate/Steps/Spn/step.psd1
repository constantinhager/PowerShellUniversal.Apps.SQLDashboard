@{
    Name           = 'Spn'
    Version        = '1.1.0'
    Owner          = 'SQL Install Wizard'
    OwnerTeam      = 'SQL'
    Description    = 'Registers the missing service principal names; reports them for the AD team when the rights are missing, and stops when another account holds one, which breaks Kerberos logins.'
    Phase          = 'PostInstall'
    Order          = 30
    Scope          = 'EveryNode'
    Topologies     = @('Standalone')
    RequiresReboot = $false
    Idempotent     = $true
    ExecutionModes = @('Execute')
}