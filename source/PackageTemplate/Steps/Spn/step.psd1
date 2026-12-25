@{
    Name           = 'Spn'
    Version        = '2.0.0'
    Owner          = 'SQL Install Wizard'
    OwnerTeam      = 'AD'
    Description    = 'Derives the service principal names from the node name, domain, instance, and port, and checks them over LDAP before the install; in Execute registers the missing ones, and stops when another account holds one, which breaks Kerberos logins.'
    Phase          = 'PreInstall'
    Order          = 35
    Scope          = 'EveryNode'
    Topologies     = @('Standalone')
    RequiresReboot = $false
    Idempotent     = $true
    ExecutionModes = @('Execute', 'Verify', 'Handoff')
}
