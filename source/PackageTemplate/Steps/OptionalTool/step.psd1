@{
    Name           = 'OptionalTool'
    Version        = '1.0.0'
    Owner          = 'SQL Install Wizard'
    OwnerTeam      = 'SQL'
    Description    = 'Installs the chosen community tools: Ola Hallengren maintenance solution, sp_WhoIsActive, First Responder Kit.'
    Phase          = 'PostInstall'
    Order          = 100
    Scope          = 'EveryNode'
    Topologies     = @('Standalone')
    RequiresReboot = $false
    Idempotent     = $true
    ExecutionModes = @('Execute')
}