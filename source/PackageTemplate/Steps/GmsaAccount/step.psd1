@{
    Name           = 'GmsaAccount'
    Version        = '1.0.0'
    Owner          = 'SQL Install Wizard'
    OwnerTeam      = 'AD'
    Description    = 'Checks over LDAP that every gMSA of the definition exists and that every node may retrieve its password; in Execute creates it in the gMSA OU or adds the missing nodes, with the Active Directory module of the run host.'
    Phase          = 'PreInstall'
    Order          = 25
    Scope          = 'FirstNode'
    Topologies     = @('Standalone')
    RequiresReboot = $false
    Idempotent     = $true
    ExecutionModes = @('Execute', 'Verify', 'Handoff')
}
