@{
    Name           = 'GmsaRetrieval'
    Version        = '1.0.0'
    Owner          = 'SQL Install Wizard'
    OwnerTeam      = 'SQL'
    Description    = 'Checks that the node may retrieve the password of every gMSA the instance uses.'
    Phase          = 'PreInstall'
    Order          = 30
    Scope          = 'EveryNode'
    Topologies     = @('Standalone')
    RequiresReboot = $false
    Idempotent     = $true
    ExecutionModes = @('Execute')
}