@{
    Name           = 'AdPowerShell'
    Version        = '1.0.0'
    Owner          = 'SQL Install Wizard'
    OwnerTeam      = 'SQL'
    Description    = 'Installs the Active Directory module (RSAT-AD-PowerShell) that the gMSA test needs, when an account is a gMSA.'
    Phase          = 'PreInstall'
    Order          = 20
    Scope          = 'EveryNode'
    Topologies     = @('Standalone')
    RequiresReboot = $false
    Idempotent     = $true
    ExecutionModes = @('Execute')
}