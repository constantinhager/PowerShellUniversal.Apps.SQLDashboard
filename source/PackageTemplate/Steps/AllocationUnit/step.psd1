@{
    Name           = 'AllocationUnit'
    Version        = '1.0.0'
    Owner          = 'SQL Install Wizard'
    OwnerTeam      = 'SQL'
    Description    = 'Checks that the data, log, and TempDB volumes use a 64 KB allocation unit; warns and never formats.'
    Phase          = 'PreInstall'
    Order          = 45
    Scope          = 'EveryNode'
    Topologies     = @('Standalone')
    RequiresReboot = $false
    Idempotent     = $true
    ExecutionModes = @('Execute')
}
