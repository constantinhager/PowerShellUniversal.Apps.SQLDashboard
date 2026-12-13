@{
    Name           = 'TlsCertificate'
    Version        = '1.0.0'
    Owner          = 'SQL Install Wizard'
    OwnerTeam      = 'SQL'
    Description    = 'Binds the TLS certificate with the configured thumbprint.'
    Phase          = 'PostInstall'
    Order          = 20
    Scope          = 'EveryNode'
    Topologies     = @('Standalone')
    RequiresReboot = $false
    Idempotent     = $true
    ExecutionModes = @('Execute')
}