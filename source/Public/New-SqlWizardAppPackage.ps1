function New-SqlWizardAppPackage {
    <#
    .SYNOPSIS
        Generates the install package of a saved definition version.

    .DESCRIPTION
        Generates the zip package of a saved version of an install definition
        with New-SqlWizardPackage: it checks the settings of every node, renders
        the files, parses every script, scans for secrets, and hashes the
        content. Without -Version the latest version is used. Generating the
        same version again returns the existing package. Uses the signed-in
        PSU user and roles. Needs the Author permission on the definition's
        customer; a reader gets an UnauthorizedAccessException.

    .PARAMETER DefinitionId
        ID of the install definition whose version is packaged.

    .PARAMETER Version
        Version number to package; defaults to the latest saved version.

    .EXAMPLE
        New-SqlWizardAppPackage -DefinitionId $DefinitionId -Confirm:$false

        Generates the package of the latest version and returns its record.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $DefinitionId,

        [Parameter()]
        [ValidateRange(1, [int]::MaxValue)]
        [int]
        $Version
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $definition = Get-SqlWizardDefinition -Context $context -Id $DefinitionId
    if (-not $definition) {
        throw [System.Management.Automation.ItemNotFoundException]::new("Install definition '$DefinitionId' was not found.")
    }
    if (-not $PSBoundParameters.ContainsKey('Version')) {
        $Version = $definition.LatestVersion
    }
    $definitionVersion = if ($Version -gt 0) {
        Get-SqlWizardDefinitionVersion -Context $context -DefinitionId $DefinitionId -Version $Version
    }
    if (-not $definitionVersion) {
        throw [System.Management.Automation.ItemNotFoundException]::new("Install definition '$($definition.Name)' has no saved version $Version.")
    }

    if (-not $PSCmdlet.ShouldProcess("$($definition.Name) version $Version", 'Generate install package')) {
        return
    }
    New-SqlWizardPackage -Context $context -DefinitionVersionId $definitionVersion.Id -Confirm:$false
}
