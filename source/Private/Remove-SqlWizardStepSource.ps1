function Remove-SqlWizardStepSource {
    <#
    .SYNOPSIS
        Removes a step source that no imported version came from.

    .DESCRIPTION
        Deletes a registered step source. A source that an imported step
        module version came from stays, because the version records where it
        came from, and the built-in source of the sample module stays too.
        Only an Administrator may remove a source.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER Id
        ID of the step source, from Get-SqlWizardStepSource.

    .EXAMPLE
        Remove-SqlWizardStepSource -Context $context -Id $sourceId

        Removes the source when nothing was imported from it.

    .OUTPUTS
        None
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Id
    )

    $source = Get-SqlWizardStepSource -Context $Context -Id $Id
    if (-not $source) {
        throw [System.Management.Automation.ItemNotFoundException]::new("The step source $Id does not exist.")
    }
    if ($source.Kind -eq 'BuiltIn') {
        throw [System.InvalidOperationException]::new('The built-in source of the sample step cannot be removed.')
    }
    if ($source.ImportedVersions -gt 0) {
        throw [System.InvalidOperationException]::new("$($source.ImportedVersions) imported version(s) came from $($source.Name), so the source stays as their record.")
    }
    if (-not $PSCmdlet.ShouldProcess($source.Name, 'Remove the step source')) {
        return
    }
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'DELETE FROM StepSource WHERE Id = $Id;' -Parameter @{ Id = $Id }
    }
    finally {
        $connection.Dispose()
    }
    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) removed the step source $($source.Name)." -Tag 'StepLibrary', 'Audit' -Data @{ Source = $source.Name; UserName = $Context.UserName }
}
