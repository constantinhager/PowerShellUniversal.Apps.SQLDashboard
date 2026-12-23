function Set-SqlWizardCustomerStep {
    <#
    .SYNOPSIS
        Enables, deprecates, retires, or turns off a step version for one customer.

    .DESCRIPTION
        Sets the state of a step version for one customer (plan Q2-1, P36):
        Enabled lets the customer's definitions choose it; Deprecated keeps
        it for the definitions that use it, but new choices are not offered;
        Retired and Off remove it from the customer's choices. Retired and
        Off are refused while the latest saved version of one of the
        customer's definitions pins the step; older versions keep
        regenerating from the step cache, which is never changed (P19). A
        version the library retired cannot be enabled. Only an Administrator
        may change the state for now; the role <Customer>-StepMaintainer
        follows with the step pages (P35).

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER CustomerId
        ID of the customer whose steps change.

    .PARAMETER StepVersionId
        ID of the step version, from Get-SqlWizardStepLibrary.

    .PARAMETER State
        Enabled, Deprecated, Retired, or Off.

    .EXAMPLE
        Set-SqlWizardCustomerStep -Context $context -CustomerId $customerId -StepVersionId $stepId -State Enabled

        Lets the customer's definitions choose the step.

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
        $CustomerId,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $StepVersionId,

        [Parameter(Mandatory)]
        [ValidateSet('Enabled', 'Deprecated', 'Retired', 'Off')]
        [string]
        $State
    )

    if (-not $Context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator can change the steps of a customer.')
    }
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $access = Get-SqlWizardCustomerAccess -Context $Context -Connection $connection
        if (-not $access.ContainsKey($CustomerId)) {
            throw [System.UnauthorizedAccessException]::new('You have no access to this customer.')
        }
        $step = Invoke-SqlWizardQuery -Connection $connection -CommandText @'
SELECT v.Name, m.ModuleName, m.Version AS ModuleVersion, m.Status
FROM StepVersion v JOIN StepModuleVersion m ON m.Id = v.ModuleVersionId WHERE v.Id = $Id;
'@ -Parameter @{ Id = $StepVersionId } | Select-Object -First 1
        if (-not $step) {
            throw [System.Management.Automation.ItemNotFoundException]::new("The step version $StepVersionId does not exist.")
        }
        if ($State -eq 'Enabled' -and $step.Status -eq 'Retired') {
            throw [System.InvalidOperationException]::new("$($step.ModuleName) $($step.ModuleVersion) is retired in the library and cannot be enabled.")
        }
        if ($State -in 'Retired', 'Off') {
            $users = @(Invoke-SqlWizardQuery -Connection $connection -CommandText @'
SELECT d.Name FROM StepSelection s
JOIN DefinitionVersion v ON v.Id = s.DefinitionVersionId
JOIN InstallDefinition d ON d.Id = v.DefinitionId
WHERE s.StepVersionId = $StepVersionId AND d.CustomerId = $CustomerId
  AND v.Version = (SELECT MAX(Version) FROM DefinitionVersion WHERE DefinitionId = d.Id)
ORDER BY d.Name;
'@ -Parameter @{ StepVersionId = $StepVersionId; CustomerId = $CustomerId } | ForEach-Object -Process { $_.Name })
            if ($users.Count -gt 0) {
                throw [System.InvalidOperationException]::new("$($step.Name) is used by $($users -join ', '); deprecate it instead, or save those definitions without it first.")
            }
        }
        if (-not $PSCmdlet.ShouldProcess("$($step.Name) of $($step.ModuleName) $($step.ModuleVersion)", "Set the state $State for the customer")) {
            return
        }
        if ($State -eq 'Off') {
            $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'DELETE FROM CustomerStep WHERE CustomerId = $CustomerId AND StepVersionId = $StepVersionId;' -Parameter @{ CustomerId = $CustomerId; StepVersionId = $StepVersionId }
        }
        else {
            $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText @'
INSERT INTO CustomerStep (CustomerId, StepVersionId, State, ChangedAt, ChangedBy) VALUES ($CustomerId, $StepVersionId, $State, $ChangedAt, $ChangedBy)
ON CONFLICT (CustomerId, StepVersionId) DO UPDATE SET State = excluded.State, ChangedAt = excluded.ChangedAt, ChangedBy = excluded.ChangedBy;
'@ -Parameter @{ CustomerId = $CustomerId; StepVersionId = $StepVersionId; State = $State; ChangedAt = [datetime]::UtcNow.ToString('o'); ChangedBy = $Context.UserName }
        }
    }
    finally {
        $connection.Dispose()
    }
    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) set $($step.Name) of $($step.ModuleName) $($step.ModuleVersion) to $State for customer $CustomerId." -Tag 'StepLibrary', 'Audit' -Data @{ Step = $step.Name; Module = $step.ModuleName; Version = $step.ModuleVersion; State = $State; CustomerId = $CustomerId; UserName = $Context.UserName }
    Get-SqlWizardStepLibrary -Context $Context -CustomerId $CustomerId | ForEach-Object -Process { $_.Steps } | Where-Object -Property Id -EQ $StepVersionId
}
