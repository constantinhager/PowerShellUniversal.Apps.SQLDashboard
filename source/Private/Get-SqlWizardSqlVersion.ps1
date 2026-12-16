function Get-SqlWizardSqlVersion {
    <#
    .SYNOPSIS
        Returns the SQL Server versions the wizard offers on a given day.

    .DESCRIPTION
        Reads the lifecycle data from the SqlVersion table. A version is
        offered while its last day of extended support has not passed and the
        pinned dbatools version can install it. A version within 12 months of
        that day carries a warning. The list is data, not code, so a new
        version or a corrected date needs only a database change.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext; only its database path
        is used, because the lifecycle data belongs to no customer.

    .PARAMETER AsOf
        Day to evaluate the lifecycle for. Defaults to today; tests pass a
        fixed day.

    .PARAMETER IncludeUnavailable
        Also returns versions that are not offered, for the version admin page.

    .EXAMPLE
        Get-SqlWizardSqlVersion -Context $context | Where-Object EndOfSupportWarning

        Lists the offered versions that leave extended support within 12 months.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter()]
        [datetime]
        $AsOf = (Get-Date),

        [Parameter()]
        [switch]
        $IncludeUnavailable
    )

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $rows = Invoke-SqlWizardQuery -Connection $connection -CommandText 'SELECT Version, Name, ExtendedEnd, DbatoolsSupported FROM SqlVersion ORDER BY Version;'
    }
    finally {
        $connection.Dispose()
    }

    $day = $AsOf.Date
    foreach ($row in $rows) {
        $extendedEnd = [datetime]::ParseExact($row.ExtendedEnd, 'yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture)
        $isAvailable = $extendedEnd -ge $day -and $row.DbatoolsSupported -eq 1

        if (-not $isAvailable -and -not $IncludeUnavailable) {
            continue
        }

        [pscustomobject]@{
            PSTypeName          = 'SqlWizard.SqlVersion'
            Version             = $row.Version
            Name                = $row.Name
            ExtendedEnd         = $extendedEnd
            DaysLeft            = [int]($extendedEnd - $day).TotalDays
            DbatoolsSupported   = [bool]$row.DbatoolsSupported
            IsAvailable         = $isAvailable
            EndOfSupportWarning = $isAvailable -and $extendedEnd -lt $day.AddMonths(12)
        }
    }
}
