function Set-SqlWizardSqlVersion {
    <#
    .SYNOPSIS
        Adds a SQL Server version to the lifecycle table or changes one.

    .DESCRIPTION
        Writes one row of the SqlVersion table: the display name, the last day
        of Microsoft extended support, and whether the pinned dbatools version
        can install it. Step 2 offers a version while that day has not passed
        and dbatools supports it (spec section Supported versions). A row is
        never deleted, so definitions keep their version; a version leaves
        step 2 by its end date or by turning dbatools support off. Only a
        caller with the PSU role Administrator may change the table.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext. Must hold the PSU role
        Administrator.

    .PARAMETER Version
        Major version as four digits, for example 2025. It identifies the row.

    .PARAMETER Name
        Display name in step 2, for example SQL Server 2025.

    .PARAMETER ExtendedEnd
        Last day of extended support, as the Microsoft lifecycle page shows it.

    .PARAMETER DbatoolsSupported
        Whether Install-DbaInstance of the pinned dbatools version accepts the
        version.

    .EXAMPLE
        Set-SqlWizardSqlVersion -Context $context -Version '2025' -Name 'SQL Server 2025' -ExtendedEnd '2036-01-06' -DbatoolsSupported $true

        Adds SQL Server 2025, or updates its row.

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
        [ValidatePattern('^\d{4}$')]
        [string]
        $Version,

        [Parameter(Mandatory)]
        [ValidateLength(1, 64)]
        [string]
        $Name,

        [Parameter(Mandatory)]
        [datetime]
        $ExtendedEnd,

        [Parameter(Mandatory)]
        [bool]
        $DbatoolsSupported
    )

    if (-not $Context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator can change the SQL Server versions.')
    }

    if (-not $PSCmdlet.ShouldProcess("SQL Server $Version", 'Set lifecycle data')) {
        return
    }

    $parameters = @{
        Version           = $Version
        Name              = $Name.Trim()
        ExtendedEnd       = $ExtendedEnd.ToString('yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture)
        DbatoolsSupported = [int]$DbatoolsSupported
    }
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter $parameters -CommandText @'
INSERT INTO SqlVersion (Version, Name, ExtendedEnd, DbatoolsSupported) VALUES ($Version, $Name, $ExtendedEnd, $DbatoolsSupported)
ON CONFLICT (Version) DO UPDATE SET Name = excluded.Name, ExtendedEnd = excluded.ExtendedEnd, DbatoolsSupported = excluded.DbatoolsSupported;
'@
    }
    finally {
        $connection.Dispose()
    }

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) set SQL Server $Version to '$($parameters.Name)', extended support until $($parameters.ExtendedEnd), dbatools support $DbatoolsSupported." -Tag 'SqlVersion', 'Audit' -Data @{ Version = $Version; ExtendedEnd = $parameters.ExtendedEnd; DbatoolsSupported = $DbatoolsSupported; UserName = $Context.UserName }
    Get-SqlWizardSqlVersion -Context $Context -IncludeUnavailable | Where-Object -Property Version -EQ $Version
}
