function Get-SqlWizardAppCollation {
    <#
    .SYNOPSIS
        Returns the SQL Server collations the wizard offers in step 3.

    .DESCRIPTION
        Reads the collation names from Data\Collations.txt of the module, the
        list sys.fn_helpcollations() returns on SQL Server 2022, and keeps it
        for the life of the module. Lines starting with # are comments. The
        setup of the chosen SQL Server version still rejects a collation it
        does not know, for example a UTF-8 collation on SQL Server 2017.

    .EXAMPLE
        Get-SqlWizardAppCollation | Where-Object { $_ -like 'Latin1_General*' }

        Lists the Latin1_General collations.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param ()

    if (-not $script:sqlWizardCollations) {
        $path = Join-Path -Path $PSScriptRoot -ChildPath 'Data\Collations.txt'
        $script:sqlWizardCollations = @([System.IO.File]::ReadAllLines($path) | Where-Object -FilterScript { $_ -and -not $_.StartsWith('#') })
    }
    $script:sqlWizardCollations
}
