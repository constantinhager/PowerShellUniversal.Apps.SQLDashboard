@{
    Name           = 'InstallMedia'
    Version        = '1.0.0'
    Owner          = 'SQL Install Wizard'
    OwnerTeam      = 'SQL'
    Description    = 'Copies the setup and update media to the node over WinRM and checks their SHA-256 hashes, in media mode Copy.'
    Phase          = 'PreInstall'
    Order          = 40
    Scope          = 'EveryNode'
    Topologies     = @('Standalone')
    RequiresReboot = $false
    Idempotent     = $true
    ExecutionModes = @('Execute')
}