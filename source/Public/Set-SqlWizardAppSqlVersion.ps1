function Set-SqlWizardAppSqlVersion {
    <#
    .SYNOPSIS
        Adds or changes a SQL Server version of the lifecycle table, for the versions admin page.

    .DESCRIPTION
        Called from the SQL Server versions admin page by a signed-in PSU
        Administrator; the user comes from the app's $User and $Roles, never
        from a parameter. Checks the input and writes the version's name,
        last day of extended support, and dbatools support. Step 2 offers a
        version while that day has not passed and dbatools supports it.
        Versions are never deleted, so saved definitions keep theirs.

    .PARAMETER Version
        Major version as four digits, for example 2025.

    .PARAMETER Name
        Display name in step 2, for example SQL Server 2025. Defaults to
        SQL Server followed by the version.

    .PARAMETER ExtendedEnd
        Last day of extended support from the Microsoft lifecycle page, as a
        date or as text in the form yyyy-MM-dd.

    .PARAMETER DbatoolsSupported
        Whether Install-DbaInstance of the pinned dbatools version can
        install the version.

    .EXAMPLE
        Set-SqlWizardAppSqlVersion -Version '2025' -ExtendedEnd '2036-01-06' -DbatoolsSupported $true

        Adds SQL Server 2025 or updates its row.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [string]
        $Version,

        [Parameter()]
        [string]
        $Name,

        [Parameter(Mandatory)]
        [string]
        $ExtendedEnd,

        [Parameter(Mandatory)]
        [bool]
        $DbatoolsSupported
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator can change the SQL Server versions.')
    }

    $Version = $Version.Trim()
    if ($Version -notmatch '^\d{4}$') {
        throw [System.ArgumentException]::new("Enter the version as four digits, for example 2025.")
    }
    $endDate = [datetime]::MinValue
    if (-not [datetime]::TryParseExact($ExtendedEnd.Trim(), 'yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$endDate)) {
        throw [System.ArgumentException]::new("Enter the last day of extended support as yyyy-MM-dd, for example 2036-01-06.")
    }
    if ([string]::IsNullOrWhiteSpace($Name)) {
        $Name = "SQL Server $Version"
    }
    elseif ($Name.Trim().Length -gt 64) {
        throw [System.ArgumentException]::new('Enter a name of at most 64 characters.')
    }

    if (-not $PSCmdlet.ShouldProcess("SQL Server $Version", 'Set lifecycle data')) {
        return
    }

    Set-SqlWizardSqlVersion -Context $context -Version $Version -Name $Name.Trim() -ExtendedEnd $endDate -DbatoolsSupported $DbatoolsSupported -Confirm:$false
}
