function Get-SqlWizardSoftwareRequirement {
    <#
    .SYNOPSIS
        Returns the software version an administrator requires.

    .DESCRIPTION
        Reads the SoftwareRequirement table: the required version of a
        product, when and by whom it was set. Returns nothing when no
        version is set. Generate records the required SSMS version in every
        package, so the ManagementStudio step installs or reports against it.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER Name
        Product whose required version is read; only SSMS so far.

    .EXAMPLE
        (Get-SqlWizardSoftwareRequirement -Context $context -Name SSMS).Version

        Returns the required SSMS version, for example 22.13.2.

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
        [ValidateSet('SSMS')]
        [string]
        $Name = 'SSMS'
    )

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $rows = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Name = $Name } -CommandText 'SELECT Name, Version, ChangedAt, ChangedBy FROM SoftwareRequirement WHERE Name = $Name;')
    }
    finally {
        $connection.Dispose()
    }
    foreach ($row in $rows) {
        [pscustomobject]@{
            PSTypeName = 'SqlWizard.SoftwareRequirement'
            Name       = [string]$row.Name
            Version    = [string]$row.Version
            ChangedAt  = [datetime]::Parse([string]$row.ChangedAt, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind)
            ChangedBy  = [string]$row.ChangedBy
        }
    }
}
