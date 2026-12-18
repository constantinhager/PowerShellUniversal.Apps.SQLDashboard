function Set-SqlWizardSoftwareRequirement {
    <#
    .SYNOPSIS
        Sets the software version an administrator requires.

    .DESCRIPTION
        Writes the required version of a product to the SoftwareRequirement
        table, with the time and the administrator. Packages generated
        afterwards record the new version; packages generated before keep
        theirs. Only a caller with the PSU role Administrator may set it.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext. Must hold the PSU role
        Administrator.

    .PARAMETER Name
        Product whose required version is set; only SSMS so far.

    .PARAMETER Version
        Required version as Microsoft displays it, for example 22.13.2. For
        SSMS the major version must be 22, the version the package installs.

    .EXAMPLE
        Set-SqlWizardSoftwareRequirement -Context $context -Name SSMS -Version '22.13.2'

        Requires SSMS 22.13.2 in packages generated from now on.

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

        [Parameter()]
        [ValidateSet('SSMS')]
        [string]
        $Name = 'SSMS',

        [Parameter(Mandatory)]
        [string]
        $Version
    )

    if (-not $Context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator can change the required software versions.')
    }
    $text = $Version.Trim()
    $parsed = $null
    if ($text -notmatch '^\d{1,3}(\.\d{1,5}){1,3}$' -or -not [version]::TryParse($text, [ref]$parsed)) {
        throw [System.ArgumentException]::new("'$Version' is not a version such as 22.13.2.")
    }
    if ($Name -ceq 'SSMS' -and $parsed.Major -ne 22) {
        throw [System.ArgumentException]::new("The package installs SSMS 22; $text is another major version.")
    }
    if (-not $PSCmdlet.ShouldProcess($Name, "Require version $text")) {
        return
    }

    $parameters = @{
        Name      = $Name
        Version   = $text
        ChangedAt = [datetime]::UtcNow.ToString('o', [System.Globalization.CultureInfo]::InvariantCulture)
        ChangedBy = [string]$Context.UserName
    }
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter $parameters -CommandText @'
INSERT INTO SoftwareRequirement (Name, Version, ChangedAt, ChangedBy) VALUES ($Name, $Version, $ChangedAt, $ChangedBy)
ON CONFLICT (Name) DO UPDATE SET Version = excluded.Version, ChangedAt = excluded.ChangedAt, ChangedBy = excluded.ChangedBy;
'@
    }
    finally {
        $connection.Dispose()
    }
    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) requires $Name $text." -Tag 'SoftwareRequirement', 'Audit' -Data @{ Name = $Name; Version = $text; UserName = $Context.UserName }
    Get-SqlWizardSoftwareRequirement -Context $Context -Name $Name
}
