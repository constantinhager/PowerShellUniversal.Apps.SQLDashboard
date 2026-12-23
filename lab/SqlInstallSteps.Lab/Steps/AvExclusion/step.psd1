@{
    Name            = 'AvExclusion'
    Version         = '1.0.0'
    Owner           = 'SQL Install Wizard lab'
    OwnerTeam       = 'SQL'
    Description     = 'Excludes the data, log, TempDB, and backup folders of the instance from Microsoft Defender Antivirus scans.'
    Phase           = 'PreInstall'
    Order           = 60
    Scope           = 'EveryNode'
    Topologies      = @('Standalone')
    Environments    = @()
    Parameters      = @(
        @{
            Name     = 'ExtraPaths'
            Type     = 'string[]'
            Required = $false
            Label    = 'More folders'
            Help     = 'Folders to exclude besides the data, log, TempDB, and backup folders, for example a full-text catalog folder.'
        }
    )
    DependsOn       = @()
    RequiresReboot  = $false
    Idempotent      = $true
    ExecutionModes  = @('Execute', 'Verify', 'Handoff')
    RequestTemplate = 'Please exclude these folders on {ComputerName} from Microsoft Defender Antivirus scans: {Paths}. They hold the SQL Server data, log, TempDB, and backup files.'
}
