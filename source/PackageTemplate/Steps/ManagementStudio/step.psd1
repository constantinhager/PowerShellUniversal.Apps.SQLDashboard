@{
    Name           = 'ManagementStudio'
    Version        = '1.0.0'
    Owner          = 'SQL Install Wizard'
    OwnerTeam      = 'SQL'
    Description    = 'Installs or updates SQL Server Management Studio 22 from the offline layout on the media share when the definition chooses it, and reports the SSMS version of every node.'
    Phase          = 'PostInstall'
    Order          = 110
    Scope          = 'EveryNode'
    Topologies     = @('Standalone')
    RequiresReboot = $false
    Idempotent     = $true
    ExecutionModes = @('Execute')
}
