function New-SqlWizardProfileLayer {
    <#
    .SYNOPSIS
        Adds a profile layer to a customer.

    .DESCRIPTION
        Adds a layer, such as Environment, Application, or Site, at the end of
        the customer's merge order (phase 2 plan P33). The name follows the
        rule for profile names and is unique within the customer. Needs the
        customer's Admin role or the PSU role Administrator (plan P30); for a
        customer the caller cannot administer the error is the same as for an
        unknown customer.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER CustomerId
        ID of the customer that gets the layer.

    .PARAMETER Name
        Name of the layer, for example Application.

    .EXAMPLE
        New-SqlWizardProfileLayer -Context $context -CustomerId $customer.Id -Name 'Application'

        Adds the layer Application after the customer's other layers.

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
        [string]
        $Name
    )

    $Name = $Name.Trim()
    $nameError = Test-SqlWizardValue -Kind ProfileName -Value $Name
    if ($nameError) {
        throw [System.ArgumentException]::new("Layer name: $nameError")
    }
    if (-not $PSCmdlet.ShouldProcess($Name, 'Add profile layer')) {
        return
    }

    $layerId = [guid]::NewGuid().ToString()
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        if (-not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -ItemType Customer -Id $CustomerId -Permission Admin)) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Customer '$CustomerId' was not found, or it is deactivated.")
        }
        if ([int](Invoke-SqlWizardQuery -Connection $connection -As Scalar -Parameter @{ CustomerId = $CustomerId; Name = $Name } -CommandText 'SELECT COUNT(*) FROM ProfileLayer WHERE CustomerId = $CustomerId AND Name = $Name;') -gt 0) {
            throw [System.InvalidOperationException]::new("A layer named $Name exists already. Choose another name.")
        }
        $position = 1 + [int](Invoke-SqlWizardQuery -Connection $connection -As Scalar -Parameter @{ CustomerId = $CustomerId } -CommandText 'SELECT COALESCE(MAX(Position), 0) FROM ProfileLayer WHERE CustomerId = $CustomerId;')
        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{ Id = $layerId; CustomerId = $CustomerId; Name = $Name; Position = $position } -CommandText 'INSERT INTO ProfileLayer (Id, CustomerId, Name, Position) VALUES ($Id, $CustomerId, $Name, $Position);'
    }
    finally {
        $connection.Dispose()
    }

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) added the profile layer $Name for customer $CustomerId." -Tag 'Profile', 'Audit' -Data @{ LayerId = $layerId; CustomerId = $CustomerId; UserName = $Context.UserName }
    Get-SqlWizardProfileLayer -Context $Context -Id $layerId
}
