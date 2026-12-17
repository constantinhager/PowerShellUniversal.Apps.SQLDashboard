@{
    Name           = 'OptionalTool'
    Version        = '1.1.0'
    Owner          = 'SQL Install Wizard'
    OwnerTeam      = 'SQL'
    Description    = 'Installs the chosen community tools: Ola Hallengren maintenance solution, sp_WhoIsActive, First Responder Kit; from the archives in toolsPath when it is set, otherwise as dbatools provides them.'
    Phase          = 'PostInstall'
    Order          = 100
    Scope          = 'EveryNode'
    Topologies     = @('Standalone')
    RequiresReboot = $false
    Idempotent     = $true
    ExecutionModes = @('Execute')
}