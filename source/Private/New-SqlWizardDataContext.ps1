function New-SqlWizardDataContext {
    <#
    .SYNOPSIS
        Creates the caller context that every data access function needs.

    .DESCRIPTION
        Returns an object with the database path, the signed-in user name, and
        the user's PSU roles. Every data access function takes this context and
        resolves the roles to the customers the caller may read or author. A
        caller with the PSU role Administrator sees every customer.

    .PARAMETER UserName
        Name of the signed-in user, for example the PSU variable $User. Drafts
        and audit columns record this name.

    .PARAMETER Role
        PSU roles of the signed-in user, for example the PSU variable $Roles.
        Customer roles from the CustomerRole table grant access to customers.

    .PARAMETER DatabasePath
        Full path of the SQLite database.         Defaults to the setting
                SqlInstallWizard.Database.Path, %ProgramData%\SqlInstallWizard\wizard.db
                on the PSU host (spec A5).

    .EXAMPLE
        $context = New-SqlWizardDataContext -UserName $User -Role $Roles

        Creates the context for the user who opened the app page.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Creates an in-memory object; changes no state.'
    )]
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $UserName,

        [Parameter()]
        [AllowEmptyCollection()]
        [string[]]
        $Role = @(),

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $DatabasePath = (Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path')
    )

    [pscustomobject]@{
        PSTypeName      = 'SqlWizard.DataContext'
        UserName        = $UserName
        Roles           = [string[]]@($Role)
        IsAdministrator = $Role -contains 'Administrator'
        DatabasePath    = $DatabasePath
    }
}
