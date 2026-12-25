function Set-SqlWizardProfileLayer {
    <#
    .SYNOPSIS
        Renames a profile layer or moves it in the merge order.

    .DESCRIPTION
        Changes the name of a layer, its place in the customer's merge order,
        or both (phase 2 plan P33). A later layer wins over an earlier one when
        both set a value, so moving a layer changes which value a definition
        gets from its next saved version on. Moving renumbers the customer's
        layers from 1 without gaps. Needs the customer's Admin role or the PSU
        role Administrator (plan P30).

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER Id
        ID of the layer to rename or to move.

    .PARAMETER Name
        New name of the layer, unique within the customer.

    .PARAMETER Move
        Moves the layer one place Up (earlier, so later layers win over it) or
        Down (later, so it wins over the layers before it).

    .EXAMPLE
        Set-SqlWizardProfileLayer -Context $context -Id $layer.Id -Move Down

        Moves the layer one place later in the merge order.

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
        $Id,

        [Parameter()]
        [string]
        $Name,

        [Parameter()]
        [ValidateSet('Up', 'Down')]
        [string]
        $Move
    )

    if ($PSBoundParameters.ContainsKey('Name')) {
        $Name = $Name.Trim()
        $nameError = Test-SqlWizardValue -Kind ProfileName -Value $Name
        if ($nameError) {
            throw [System.ArgumentException]::new("Layer name: $nameError")
        }
    }
    if (-not $PSCmdlet.ShouldProcess($Id, 'Change profile layer')) {
        return
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $row = Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Id = $Id } -CommandText 'SELECT Id, CustomerId, Name FROM ProfileLayer WHERE Id = $Id;'
        if (-not $row -or -not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -ItemType Customer -Id $row.CustomerId -Permission Admin)) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Profile layer '$Id' was not found, or its customer is deactivated.")
        }
        $transaction = $connection.BeginTransaction()
        try {
            if ($PSBoundParameters.ContainsKey('Name')) {
                $duplicates = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As Scalar -Parameter @{ CustomerId = $row.CustomerId; Name = $Name; Id = $Id } -CommandText 'SELECT COUNT(*) FROM ProfileLayer WHERE CustomerId = $CustomerId AND Name = $Name AND Id <> $Id;'
                if ([int]$duplicates -gt 0) {
                    throw [System.InvalidOperationException]::new("A layer named $Name exists already. Choose another name.")
                }
                $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{ Id = $Id; Name = $Name } -CommandText 'UPDATE ProfileLayer SET Name = $Name WHERE Id = $Id;'
            }
            if ($Move) {
                $order = [System.Collections.Generic.List[string]]::new()
                foreach ($layerId in (Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -Parameter @{ CustomerId = $row.CustomerId } -CommandText 'SELECT Id FROM ProfileLayer WHERE CustomerId = $CustomerId ORDER BY Position;').Id) {
                    $order.Add([string]$layerId)
                }
                $index = $order.IndexOf($Id)
                $target = if ($Move -eq 'Up') { $index - 1 } else { $index + 1 }
                if ($target -ge 0 -and $target -lt $order.Count) {
                    $order[$index] = $order[$target]
                    $order[$target] = $Id
                }
                # Two passes keep the positions positive; the table has no unique position to collide with.
                for ($position = 0; $position -lt $order.Count; $position++) {
                    $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{ Id = $order[$position]; Position = $position + 1 } -CommandText 'UPDATE ProfileLayer SET Position = $Position WHERE Id = $Id;'
                }
            }
            $transaction.Commit()
        }
        catch {
            $transaction.Rollback()
            throw
        }
        finally {
            $transaction.Dispose()
        }
    }
    finally {
        $connection.Dispose()
    }

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) changed the profile layer $($row.Name)." -Tag 'Profile', 'Audit' -Data @{ LayerId = $Id; CustomerId = $row.CustomerId; Changed = @($PSBoundParameters.Keys | Where-Object -FilterScript { $_ -in 'Name', 'Move' }); UserName = $Context.UserName }
    Get-SqlWizardProfileLayer -Context $Context -Id $Id
}
