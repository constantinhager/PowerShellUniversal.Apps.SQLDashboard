function Get-SqlWizardCustomerAccess {
    <#
    .SYNOPSIS
        Resolves the caller's PSU roles to the customers and permissions they grant.

    .DESCRIPTION
        Returns a hashtable that maps each customer ID the caller may access to
        the highest permission, Author or Read. Customer roles from the
        CustomerRole table grant the access. A caller with the PSU role
        Administrator gets Author on every customer. Every data access function
        uses this result, so the customer check lives in one place (spec A6).
        A deactivated customer (plan P15) grants nothing, also not to an
        Administrator, unless an Administrator asks with -IncludeDeactivated.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext, with the user's PSU roles.

    .PARAMETER Connection
        Open connection from Open-SqlWizardConnection to the wizard database.

    .PARAMETER Transaction
        Active transaction on the connection, when the caller runs one.

    .PARAMETER IncludeDeactivated
        Also returns deactivated customers, for an Administrator only; the
        customer admin page uses it to list and reactivate them.

    .EXAMPLE
        $access = Get-SqlWizardCustomerAccess -Context $context -Connection $connection

        Returns, for example, @{ '<customer id>' = 'Author' }.

    .OUTPUTS
        System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [System.Object]
        $Connection,

        [Parameter()]
        [System.Object]
        $Transaction,

        [Parameter()]
        [switch]
        $IncludeDeactivated
    )

    $access = @{}

    if ($Context.IsAdministrator) {
        $administratorQuery = @{ All = [int]$IncludeDeactivated.IsPresent }
        foreach ($row in Invoke-SqlWizardQuery -Connection $Connection -Transaction $Transaction -Parameter $administratorQuery -CommandText 'SELECT Id FROM Customer WHERE $All = 1 OR DeactivatedAt IS NULL;') {
            $access[$row.Id] = 'Author'
        }
        return $access
    }

    if ($Context.Roles.Count -eq 0) {
        return $access
    }

    $queryParameters = @{
        Roles = ConvertTo-Json -InputObject @($Context.Roles) -Compress
    }
    $rows = Invoke-SqlWizardQuery -Connection $Connection -Transaction $Transaction -Parameter $queryParameters -CommandText 'SELECT r.CustomerId, r.Permission FROM CustomerRole r JOIN Customer c ON c.Id = r.CustomerId WHERE c.DeactivatedAt IS NULL AND r.RoleName IN (SELECT value FROM json_each($Roles));'

    foreach ($row in $rows) {
        if ($row.Permission -eq 'Author' -or -not $access.ContainsKey($row.CustomerId)) {
            $access[$row.CustomerId] = $row.Permission
        }
    }

    $access
}
