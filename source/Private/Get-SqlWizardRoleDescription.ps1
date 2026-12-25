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
        Permission the role grants on the customer: Read, Author, Admin,
        StepMaintainer, or OwnerTeam.

    .PARAMETER CustomerName
        Name of the customer the role belongs to.

    .PARAMETER TeamName
        Name of the owner team, for the permission OwnerTeam; without it the
        text names no team, as when a customer is reactivated.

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
        [ValidateSet('Read', 'Author', 'Admin', 'StepMaintainer', 'OwnerTeam')]
        [string]
        $Permission,

        [Parameter(Mandatory)]
        [string]
        $CustomerName,

        [Parameter()]
        [string]
        $TeamName
    )

    if ($Permission -eq 'OwnerTeam') {
        $team = if ($TeamName) { "the owner team $TeamName of" } else { 'an owner team of' }
        return "SQL Server install wizard: see and complete the prerequisite requests for $team customer $CustomerName."
    }

    $verb = switch ($Permission) {
        'Admin' { 'change the profiles of, run the wizard for, and generate packages for' }
        'Author' { 'run the wizard and generate packages for' }
        'StepMaintainer' { 'enable and retire custom install steps for, and view the definitions of' }
        default { 'view the definitions and packages of' }
    }
    "SQL Server install wizard: $verb customer $CustomerName."
}