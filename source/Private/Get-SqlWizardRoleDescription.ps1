function Get-SqlWizardRoleDescription {
    <#
    .SYNOPSIS
        Returns the description of a customer's PSU role.

    .DESCRIPTION
        Builds the text the app writes into the description of a PSU role it
        creates for a customer, so the PSU admin console says what the role
        grants. Adding a customer, changing its groups, and reactivating it
        all use the same text.

    .PARAMETER Permission
        Permission the role grants on the customer: Read, Author, or Admin.

    .PARAMETER CustomerName
        Name of the customer the role belongs to.

    .EXAMPLE
        Get-SqlWizardRoleDescription -Permission Author -CustomerName 'Contoso'

        Returns 'SQL Server install wizard: run the wizard and generate
        packages for customer Contoso.'

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [ValidateSet('Read', 'Author', 'Admin')]
        [string]
        $Permission,

        [Parameter(Mandatory)]
        [string]
        $CustomerName
    )

    $verb = switch ($Permission) {
        'Admin' { 'change the profiles of, run the wizard for, and generate packages for' }
        'Author' { 'run the wizard and generate packages for' }
        default { 'view the definitions and packages of' }
    }
    "SQL Server install wizard: $verb customer $CustomerName."
}