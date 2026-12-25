function Set-SqlWizardStepModuleStatus {
    <#
    .SYNOPSIS
        Retires an imported step module version, or takes it back to Deprecated.

    .DESCRIPTION
        Sets the library status of one imported step module version. Retired
        removes every step of the version from the choices of every customer
        and cannot be enabled again (spec step lifecycle); it is refused while
        the latest saved version of any definition uses one of its steps, and
        the message names the customers and definitions. Deprecated takes a
        retired version back. The step cache keeps the files either way, so
        older definition versions regenerate unchanged (plan P19). Only an
        Administrator may change the status.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER ModuleVersionId
        ID of the module version, from Get-SqlWizardStepLibrary.

    .PARAMETER Status
        Retired, or Deprecated to take a retired version back.

    .EXAMPLE
        Set-SqlWizardStepModuleStatus -Context $context -ModuleVersionId $moduleVersionId -Status Retired

        Retires the version when no definition's latest version uses it.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $ModuleVersionId,

        [Parameter(Mandatory)]
        [ValidateSet('Retired', 'Deprecated')]
        [string]
        $Status
    )

    if (-not $Context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator manages the step library.')
    }
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $module = Invoke-SqlWizardQuery -Connection $connection -CommandText 'SELECT ModuleName, Version, Status FROM StepModuleVersion WHERE Id = $Id;' -Parameter @{ Id = $ModuleVersionId } | Select-Object -First 1
        if (-not $module) {
            throw [System.Management.Automation.ItemNotFoundException]::new("The step module version $ModuleVersionId does not exist.")
        }
        if ($Status -eq 'Deprecated' -and $module.Status -ne 'Retired') {
            throw [System.InvalidOperationException]::new("$($module.ModuleName) $($module.Version) is not retired.")
        }
        if ($Status -eq 'Retired') {
            $usedQuery = 'SELECT DISTINCT c.Name AS CustomerName, d.Name AS DefinitionName FROM StepSelection s JOIN StepVersion sv ON sv.Id = s.StepVersionId JOIN DefinitionVersion v ON v.Id = s.DefinitionVersionId JOIN InstallDefinition d ON d.Id = v.DefinitionId JOIN Customer c ON c.Id = d.CustomerId WHERE sv.ModuleVersionId = $Id AND v.Version = (SELECT MAX(Version) FROM DefinitionVersion WHERE DefinitionId = d.Id) ORDER BY c.Name, d.Name;'
            $users = @(Invoke-SqlWizardQuery -Connection $connection -CommandText $usedQuery -Parameter @{ Id = $ModuleVersionId } | ForEach-Object -Process { "$($_.CustomerName)/$($_.DefinitionName)" })
            if ($users.Count -gt 0) {
                throw [System.InvalidOperationException]::new("$($module.ModuleName) $($module.Version) is used by $($users -join ', '); those definitions must be saved without it first.")
            }
        }
        if (-not $PSCmdlet.ShouldProcess("$($module.ModuleName) $($module.Version)", "Set the status $Status")) {
            return
        }
        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'UPDATE StepModuleVersion SET Status = $Status WHERE Id = $Id;' -Parameter @{ Id = $ModuleVersionId; Status = $Status }
    }
    finally {
        $connection.Dispose()
    }
    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) set $($module.ModuleName) $($module.Version) to $Status." -Tag 'StepLibrary', 'Audit' -Data @{ Module = $module.ModuleName; Version = $module.Version; Status = $Status; UserName = $Context.UserName }
    Get-SqlWizardStepLibrary -Context $Context | Where-Object -Property Id -EQ $ModuleVersionId
}
