@{
    Name           = 'ResourceSetting'
    Version        = '1.0.0'
    Owner          = 'SQL Install Wizard'
    OwnerTeam      = 'SQL'
    Description    = 'Sets max server memory, MAXDOP, and the cost threshold; computed values are recomputed from the real hardware.'
    Phase          = 'PostInstall'
    Order          = 40
    Scope          = 'EveryNode'
    Topologies     = @('Standalone')
    RequiresReboot = $false
    Idempotent     = $true
    ExecutionModes = @('Execute')
}