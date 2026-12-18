function Resolve-SqlWizardItemAccess {
    <#
    .SYNOPSIS
        Finds the customer of a stored item and checks the caller's permission on it.

    .DESCRIPTION
        Looks up the customer that owns a customer, install definition,
        definition version, or package by its ID. Returns the customer ID when
        the caller holds the requested permission. Returns nothing when the item
        does not exist or belongs to a customer the caller cannot access, so a
        guessed ID of another customer looks exactly like a missing one (spec
        A6). Throws only when the caller can read the item but Author is
        required.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext, with the user's PSU roles.

    .PARAMETER Connection
        Open connection from Open-SqlWizardConnection to the wizard database.

    .PARAMETER Transaction
        Active transaction on the connection, when the caller runs one.

    .PARAMETER ItemType
        Kind of item the ID belongs to: Customer, Definition, DefinitionVersion,
        or Package.

    .PARAMETER Id
        ID of the item, as stored in its Id column.

    .PARAMETER Permission
        Permission the caller needs on the item's customer: Read, Author, or
        Admin. Author includes Read, and Admin includes Author (plan P30).

    .EXAMPLE
        $customerId = Resolve-SqlWizardItemAccess -Context $context -Connection $connection -ItemType Definition -Id $definitionId -Permission Author

        Returns the definition's customer ID, or nothing when the caller cannot see the definition.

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
        [ValidateNotNull()]
        [System.Object]
        $Connection,

        [Parameter()]
        [System.Object]
        $Transaction,

        [Parameter(Mandatory)]
        [ValidateSet('Customer', 'Definition', 'DefinitionVersion', 'Package')]
        [string]
        $ItemType,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [ValidateSet('Read', 'Author', 'Admin')]
        [string]
        $Permission
    )

    $lookupQuery = switch ($ItemType) {
        'Customer' { 'SELECT Id FROM Customer WHERE Id = $Id;' }
        'Definition' { 'SELECT CustomerId FROM InstallDefinition WHERE Id = $Id;' }
        'DefinitionVersion' { 'SELECT d.CustomerId FROM DefinitionVersion v JOIN InstallDefinition d ON d.Id = v.DefinitionId WHERE v.Id = $Id;' }
        'Package' { 'SELECT d.CustomerId FROM Package p JOIN DefinitionVersion v ON v.Id = p.DefinitionVersionId JOIN InstallDefinition d ON d.Id = v.DefinitionId WHERE p.Id = $Id;' }
    }

    $customerId = Invoke-SqlWizardQuery -Connection $Connection -Transaction $Transaction -As Scalar -CommandText $lookupQuery -Parameter @{ Id = $Id }
    if (-not $customerId) {
        return
    }

    $access = Get-SqlWizardCustomerAccess -Context $Context -Connection $Connection -Transaction $Transaction
    if (-not $access.ContainsKey($customerId)) {
        # The caller sees "not found", the log the real reason.
        Write-PSFMessage -Level Warning -Message "$($Context.UserName) asked for $ItemType $Id of a customer they have no role for." -Tag 'Access', 'Denied' -Data @{ ItemType = $ItemType; Id = $Id; UserName = $Context.UserName }
        return
    }

    if ($Permission -eq 'Author' -and $access[$customerId] -ne 'Author') {
        Write-PSFMessage -Level Warning -Message "$($Context.UserName) needs Author on the customer of $ItemType $Id and has Read." -Tag 'Access', 'Denied' -Data @{ ItemType = $ItemType; Id = $Id; UserName = $Context.UserName }
        throw [System.UnauthorizedAccessException]::new("This action needs the Author permission on the customer of $ItemType '$Id'.")
    }

    if ($Permission -eq 'Admin') {
        $administered = Get-SqlWizardCustomerAccess -Context $Context -Connection $Connection -Transaction $Transaction -Administered
        if (-not $administered.ContainsKey($customerId)) {
            Write-PSFMessage -Level Warning -Message "$($Context.UserName) needs Admin on the customer of $ItemType $Id and has $($access[$customerId])." -Tag 'Access', 'Denied' -Data @{ ItemType = $ItemType; Id = $Id; UserName = $Context.UserName }
            throw [System.UnauthorizedAccessException]::new("This action needs the Admin permission on the customer of $ItemType '$Id'.")
        }
    }

    [string]$customerId
}
