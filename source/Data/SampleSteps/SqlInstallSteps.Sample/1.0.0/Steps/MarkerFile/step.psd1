@{
    Name            = 'MarkerFile'
    Version         = '1.0.0'
    Owner           = 'SQL Install Wizard'
    OwnerTeam       = 'SQL'
    Description     = 'Sample step: writes a short text file on every node to show that custom steps run. Harmless; enable it to try the step library.'
    Phase           = 'PostInstall'
    Order           = 900
    Scope           = 'EveryNode'
    Topologies      = @('Standalone', 'FCI', 'AG', 'AGOnFCI')
    Environments    = @()
    Parameters      = @(
        @{
            Name     = 'Text'
            Type     = 'string'
            Required = $false
            Label    = 'Text of the file'
            Help     = 'The line the step writes; empty: Written by the sample step of the SQL Install Wizard.'
        }
    )
    DependsOn       = @()
    RequiresReboot  = $false
    Idempotent      = $true
    ExecutionModes  = @('Execute', 'Verify', 'Handoff')
    RequestTemplate = 'Please create the file C:\ProgramData\SqlInstallSteps.Sample\marker.txt on {ComputerName} with the line: {Text}'
}
