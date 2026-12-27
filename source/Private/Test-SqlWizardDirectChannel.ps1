function Test-SqlWizardDirectChannel {
    <#
    .SYNOPSIS
        Tests whether the PSU host can read what the direct channel checks in Active Directory.

    .DESCRIPTION
        Phase 2 plan P23: the profile page tests an AD query when an
        administrator chooses the direct channel. As the account PSU runs
        as, over LDAP (Search-SqlWizardDirectory), it reads the domain's
        RootDSE, one gMSA with msDS-GroupMSAMembership, which the gMSA check
        needs and which an account may not be allowed to read, and one
        object with an MSSQLSvc SPN. Read-only. Returns Success, the
        identity asked as, and one check per test with Label, Passed (true,
        false, or null when there was nothing to read), and Detail.

    .PARAMETER Domain
        DNS name of the domain to ask; the PSU host's own domain when empty.

    .EXAMPLE
        Test-SqlWizardDirectChannel -Domain 'contoso.com'

        Returns Success and the checks Domain, gMSA, and SPN.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [AllowEmptyString()]
        [string]
        $Domain = ''
    )

    $checks = [System.Collections.Generic.List[object]]::new()
    $add = {
        param ([string]$Label, $Passed, [string]$Detail)
        $checks.Add([pscustomobject]@{ Label = $Label; Passed = $Passed; Detail = $Detail })
    }
    $finish = {
        [pscustomobject]@{
            PSTypeName = 'SqlWizard.DirectChannelTest'
            Success    = @($checks | Where-Object -FilterScript { $_.Passed -eq $false }).Count -eq 0
            Identity   = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
            Checks     = $checks.ToArray()
        }
    }

    try {
        $root = Search-SqlWizardDirectory -Domain $Domain -RootDse
        & $add 'The domain answers' $true "Domain $($root.DomainName), domain controller $($root.DnsHostName)."
        $Domain = $root.DomainName
    }
    catch {
        & $add 'The domain answers' $false "The domain$(if ($Domain) { " $Domain" } else { ' of the PSU host' }) cannot be reached: $($_.Exception.Message)"
        return (& $finish)
    }
    try {
        $gmsa = @(Search-SqlWizardDirectory -Domain $Domain -Filter '(objectClass=msDS-GroupManagedServiceAccount)' -Property 'sAMAccountName', 'msDS-GroupMSAMembership' -SizeLimit 1)
        if ($gmsa.Count -eq 0) {
            & $add 'Who may retrieve a gMSA password can be read' $null 'No gMSA in the domain yet; the first gMSA request tests it.'
        }
        elseif (@($gmsa[0].'msDS-GroupMSAMembership').Count -eq 0) {
            & $add 'Who may retrieve a gMSA password can be read' $false "The gMSA $(@($gmsa[0].sAMAccountName)[0]) shows no msDS-GroupMSAMembership: the account PSU runs as may not read it, so the gMSA check cannot pass. Grant it read access to that attribute, or use Manual upload."
        }
        else {
            & $add 'Who may retrieve a gMSA password can be read' $true "Read on the gMSA $(@($gmsa[0].sAMAccountName)[0])."
        }
    }
    catch {
        & $add 'Who may retrieve a gMSA password can be read' $false "AD could not be read: $($_.Exception.Message)"
    }
    try {
        $holder = @(Search-SqlWizardDirectory -Domain $Domain -Filter '(servicePrincipalName=MSSQLSvc/*)' -Property 'sAMAccountName' -SizeLimit 1)
        if ($holder.Count -eq 0) {
            & $add 'SPNs can be read' $null 'No MSSQLSvc SPN in the domain yet; the first SPN request tests it.'
        }
        else {
            & $add 'SPNs can be read' $true "Read on $(@($holder[0].sAMAccountName)[0])."
        }
    }
    catch {
        & $add 'SPNs can be read' $false "AD could not be read: $($_.Exception.Message)"
    }
    & $finish
}
