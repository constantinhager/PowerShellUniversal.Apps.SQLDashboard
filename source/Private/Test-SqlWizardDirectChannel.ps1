function Test-SqlWizardDirectChannel {
    <#
    .SYNOPSIS
        Tests whether the PSU host can read what the direct channel checks in Active Directory.

    .DESCRIPTION
        Phase 2 plan P23: the profile page tests an AD query when an
        administrator chooses the direct channel. As the PSU service
        account, reads the domain and a domain controller, one gMSA with
        the attribute PrincipalsAllowedToRetrieveManagedPassword, which the
        gMSA check needs and which a service account may not be allowed to
        read, and one object with an SPN. Read-only. Returns Success and
        one line per test.

    .PARAMETER Domain
        DNS name of the domain to ask; the PSU host's own domain when empty.

    .EXAMPLE
        Test-SqlWizardDirectChannel -Domain 'contoso.com'

        Returns Success and lines such as 'Domain contoso.com, domain controller DC1.contoso.com'.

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

    $lines = [System.Collections.Generic.List[string]]::new()
    $success = $true
    $server = @{}
    if ($Domain) {
        $server['Server'] = $Domain
    }
    $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
    $lines.Add("Asked as $identity, the account PSU runs as.")
    try {
        if (-not (Get-Command -Name 'Get-ADDomain' -ErrorAction SilentlyContinue)) {
            Import-Module -Name 'ActiveDirectory' -ErrorAction Stop -Verbose:$false
        }
    }
    catch {
        $lines.Add("The ActiveDirectory module is not on the PSU host: $($_.Exception.Message) Install RSAT AD PowerShell there.")
        return [pscustomobject]@{ PSTypeName = 'SqlWizard.DirectChannelTest'; Success = $false; Lines = $lines.ToArray() }
    }
    try {
        $adDomain = Get-ADDomain @server -ErrorAction Stop
        $controller = Get-ADDomainController -Discover -DomainName ([string]$adDomain.DNSRoot) -ErrorAction Stop
        $lines.Add("Domain $($adDomain.DNSRoot), domain controller $(@($controller.HostName)[0]).")
        $server['Server'] = [string]$adDomain.DNSRoot
    }
    catch {
        $lines.Add("The domain$(if ($Domain) { " $Domain" }) cannot be reached: $($_.Exception.Message)")
        return [pscustomobject]@{ PSTypeName = 'SqlWizard.DirectChannelTest'; Success = $false; Lines = $lines.ToArray() }
    }
    try {
        $gmsa = @(Get-ADServiceAccount -Filter * -ResultSetSize 1 -Properties 'PrincipalsAllowedToRetrieveManagedPassword' @server -ErrorAction Stop)
        if ($gmsa.Count -eq 0) {
            $lines.Add('No gMSA to read yet; the gMSA check is tested by the first one.')
        }
        elseif ($null -eq $gmsa[0].PrincipalsAllowedToRetrieveManagedPassword -or @($gmsa[0].PrincipalsAllowedToRetrieveManagedPassword).Count -eq 0) {
            $success = $false
            $lines.Add("The gMSA $($gmsa[0].SamAccountName) shows no principals allowed to retrieve its password: the account may not read that attribute, so the gMSA check cannot pass. Grant read access or use Manual upload.")
        }
        else {
            $lines.Add("The gMSA $($gmsa[0].SamAccountName) and its $(@($gmsa[0].PrincipalsAllowedToRetrieveManagedPassword).Count) principal(s) allowed to retrieve its password can be read.")
        }
        $spnHolder = @(Get-ADObject -LDAPFilter '(servicePrincipalName=MSSQLSvc/*)' -ResultSetSize 1 -Properties 'servicePrincipalName' @server -ErrorAction Stop)
        $lines.Add($(if ($spnHolder.Count -gt 0) { "SPNs can be read, for example on $($spnHolder[0].Name)." } else { 'No MSSQLSvc SPN to read yet; the SPN check is tested by the first one.' }))
    }
    catch {
        $success = $false
        $lines.Add("AD could not be read: $($_.Exception.Message)")
    }
    [pscustomobject]@{ PSTypeName = 'SqlWizard.DirectChannelTest'; Success = $success; Lines = $lines.ToArray() }
}
