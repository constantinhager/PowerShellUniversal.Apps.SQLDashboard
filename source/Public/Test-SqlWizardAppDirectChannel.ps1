function Test-SqlWizardAppDirectChannel {
    <#
    .SYNOPSIS
        Tests the AD query of the direct channel for a profile, for the signed-in user.

    .DESCRIPTION
        Test AD query on the card Verification of the profile editor (phase
        2 plan P23). The user comes from the app's $User and $Roles, never
        from a parameter; only the customer's Admin and an Administrator
        test it, like they set the channel. Asks the domain of the
        profile's setting domain, or the PSU host's own domain without one,
        as the PSU service account, read-only, and returns Success and one
        line per test.

    .PARAMETER ProfileId
        ID of the profile whose direct channel is tested.

    .EXAMPLE
        Test-SqlWizardAppDirectChannel -ProfileId $profile.Id

        Returns Success and lines such as 'Domain contoso.com, domain controller DC1.contoso.com'.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $ProfileId
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $connection = Open-SqlWizardConnection -DatabasePath $context.DatabasePath
    try {
        $row = Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Id = $ProfileId } -CommandText "SELECT l.CustomerId, json_extract(p.Settings, '$.domain') AS Domain FROM Profile p JOIN ProfileLayer l ON l.Id = p.LayerId WHERE p.Id = `$Id;"
        if (-not $row -or -not (Resolve-SqlWizardItemAccess -Context $context -Connection $connection -ItemType Customer -Id $row.CustomerId -Permission Admin)) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Profile '$ProfileId' was not found, or you do not administer its customer.")
        }
    }
    finally {
        $connection.Dispose()
    }
    Write-PSFMessage -Level Verbose -Message "$($context.UserName) tested the AD query of the direct channel for profile $ProfileId." -Tag 'Verification', 'Audit' -Data @{ ProfileId = $ProfileId; UserName = $context.UserName }
    Test-SqlWizardDirectChannel -Domain $(if ($row.Domain) { [string]$row.Domain } else { '' })
}
