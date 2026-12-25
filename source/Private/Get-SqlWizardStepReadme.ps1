function Get-SqlWizardStepReadme {
    <#
    .SYNOPSIS
        Returns the README of an imported step version from the step cache.

    .DESCRIPTION
        Reads Steps\<Name>\README.md of the step's module version in the step
        cache as text, for the step details on the step library and customer
        steps pages. The file is only read, never run. Returns an empty
        string when the step has no README. The library holds no customer
        data, so an Administrator and every step maintainer may read it.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER StepVersionId
        ID of the step version, from Get-SqlWizardStepLibrary.

    .PARAMETER CachePath
        Folder of the step cache. Defaults to the setting
        SqlInstallWizard.Step.CachePath.

    .EXAMPLE
        Get-SqlWizardStepReadme -Context $context -StepVersionId $stepId

        Returns the Markdown text of the step's README.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $StepVersionId,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $CachePath = (Get-PSFConfigValue -FullName 'SqlInstallWizard.Step.CachePath')
    )

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $maintained = Get-SqlWizardCustomerAccess -Context $Context -Connection $connection -StepMaintained
        if (-not $Context.IsAdministrator -and $maintained.Count -eq 0) {
            throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator or a step maintainer reads the step library.')
        }
        $step = Invoke-SqlWizardQuery -Connection $connection -CommandText 'SELECT v.Name, m.ModuleName, m.Version FROM StepVersion v JOIN StepModuleVersion m ON m.Id = v.ModuleVersionId WHERE v.Id = $Id;' -Parameter @{ Id = $StepVersionId } | Select-Object -First 1
    }
    finally {
        $connection.Dispose()
    }
    if (-not $step) {
        throw [System.Management.Automation.ItemNotFoundException]::new("The step version $StepVersionId does not exist.")
    }
    # Names come from the database, which the import filled from checked manifests.
    $path = Join-Path -Path $CachePath -ChildPath "$($step.ModuleName)\$($step.Version)\Steps\$($step.Name)\README.md"
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        [System.IO.File]::ReadAllText($path)
    }
    else {
        ''
    }
}
