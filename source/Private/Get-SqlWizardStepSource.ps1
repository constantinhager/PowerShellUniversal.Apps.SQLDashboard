function Get-SqlWizardStepSource {
    <#
    .SYNOPSIS
        Lists the sources the step library imports step modules from.

    .DESCRIPTION
        Returns the registered step sources with their kind and location: a
        PSResourceGet repository registered for the PSU service account, a
        folder, or the sample module that ships with the app (BuiltIn), whose
        Path is the module's Data\SampleSteps folder. Only
        an Administrator manages the step library, so only an Administrator
        may list its sources.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER Id
        Returns only the source with this ID.

    .EXAMPLE
        Get-SqlWizardStepSource -Context $context

        Lists every step source.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $Id
    )

    if (-not $Context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator manages the step library.')
    }
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $filter = if ($Id) { 'WHERE s.Id = $Id' } else { '' }
        $rows = Invoke-SqlWizardQuery -Connection $connection -Parameter $(if ($Id) { @{ Id = $Id } } else { @{} }) -CommandText @"
SELECT s.Id, s.Name, s.Kind, s.Location, s.CreatedAt, s.CreatedBy,
       (SELECT COUNT(*) FROM StepModuleVersion m WHERE m.SourceId = s.Id) AS ImportedVersions
FROM StepSource s $filter
ORDER BY s.Kind = 'BuiltIn', s.Name;
"@
        foreach ($row in $rows) {
            [pscustomobject]@{
                PSTypeName       = 'SqlWizard.StepSource'
                Id               = $row.Id
                Name             = $row.Name
                Kind             = $row.Kind
                Location         = $row.Location
                # The sample module moves with every app version, so its folder is resolved here.
                Path             = if ($row.Kind -eq 'BuiltIn') { Join-Path -Path $MyInvocation.MyCommand.Module.ModuleBase -ChildPath 'Data\SampleSteps' } else { $row.Location }
                ImportedVersions = [int]$row.ImportedVersions
                CreatedAt        = $row.CreatedAt
                CreatedBy        = $row.CreatedBy
            }
        }
    }
    finally {
        $connection.Dispose()
    }
}
