function Test-SqlWizardDirectCheck {
    <#
    .SYNOPSIS
        Asks Active Directory whether the work of one owner team request is done.

    .DESCRIPTION
        Phase 2 plan P23, WP16 slice 3: the direct channel runs only checks
        that ship with the app, read-only over LDAP (Search-SqlWizardDirectory)
        as the account PSU runs as; no step code runs in PSU (P18). A Gmsa
        check needs the gMSA, and every node account it names allowed in
        msDS-GroupMSAMembership, directly or through nested groups, as the
        GmsaAccount step checks it. A Spn check needs every SPN registered
        on the named account and on no other. Returns Outcome Fulfilled,
        Open (with what is missing), or Error (AD could not be asked).

    .PARAMETER Check
        Check data of the request: kind Gmsa with domain, samAccountName,
        and allowed, or kind Spn with domain, account, and spns.

    .EXAMPLE
        Test-SqlWizardDirectCheck -Check @{ kind = 'Gmsa'; domain = 'contoso.com'; samAccountName = 'sqlerp01$'; allowed = @('SQLN1$') }

        Returns Outcome Fulfilled when sqlerp01$ exists and SQLN1$ may retrieve its password.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Check
    )

    $result = {
        param ([string]$Outcome, [string]$Message)
        [pscustomobject]@{
            PSTypeName = 'SqlWizard.DirectCheckResult'
            Outcome    = $Outcome
            Message    = $Message
        }
    }
    $escape = {
        param ([string]$Value)
        $Value.Replace('\', '\5c').Replace('*', '\2a').Replace('(', '\28').Replace(')', '\29').Replace([string][char]0, '\00')
    }
    $domain = [string]$Check['domain']

    try {
        switch ([string]$Check['kind']) {
            'Gmsa' {
                $samAccountName = [string]$Check['samAccountName']
                $gmsa = @(Search-SqlWizardDirectory -Domain $domain -Filter "(&(objectClass=msDS-GroupManagedServiceAccount)(sAMAccountName=$(& $escape $samAccountName)))" -Property 'msDS-GroupMSAMembership')
                if ($gmsa.Count -eq 0) {
                    return (& $result 'Open' "The gMSA $samAccountName does not exist.")
                }
                $membership = @($gmsa[0].'msDS-GroupMSAMembership')
                if ($membership.Count -eq 0 -or $membership[0] -isnot [byte[]]) {
                    return (& $result 'Open' "The gMSA $samAccountName exists, but lists no account that may retrieve its password, or PSU may not read that list (msDS-GroupMSAMembership).")
                }
                $descriptor = [System.Security.AccessControl.RawSecurityDescriptor]::new([byte[]]$membership[0], 0)
                $allowed = @($descriptor.DiscretionaryAcl | Where-Object -FilterScript { $_.AceType -eq [System.Security.AccessControl.AceType]::AccessAllowed } | ForEach-Object -Process { $_.SecurityIdentifier.Value })
                $missing = @(foreach ($nodeAccount in @($Check['allowed'])) {
                        $computer = @(Search-SqlWizardDirectory -Domain $domain -Filter "(&(objectCategory=computer)(sAMAccountName=$(& $escape ([string]$nodeAccount))))" -Property 'objectSid')
                        if ($computer.Count -eq 0) {
                            "$nodeAccount (no such computer)"
                            continue
                        }
                        $sid = [System.Security.Principal.SecurityIdentifier]::new([byte[]]@($computer[0].objectSid)[0], 0).Value
                        $isAllowed = $allowed -contains $sid
                        foreach ($allowedSid in @($allowed | Where-Object -FilterScript { $_ -ne $sid })) {
                            if ($isAllowed) {
                                break
                            }
                            # A group: the node may retrieve the password when its computer account is a member, also through nested groups.
                            $group = @(Search-SqlWizardDirectory -Domain $domain -Filter "(&(objectCategory=group)(objectSid=$allowedSid))")
                            if ($group.Count -gt 0) {
                                $isAllowed = @(Search-SqlWizardDirectory -Domain $domain -Filter "(&(objectSid=$sid)(memberOf:1.2.840.113556.1.4.1941:=$(& $escape $group[0].DistinguishedName)))").Count -gt 0
                            }
                        }
                        if (-not $isAllowed) {
                            [string]$nodeAccount
                        }
                    })
                if ($missing.Count -gt 0) {
                    return (& $result 'Open' "The gMSA $samAccountName exists, but $($missing -join ', ') may not retrieve its password.")
                }
                return (& $result 'Fulfilled' "The gMSA $samAccountName exists; $(@($Check['allowed']) -join ', ') may retrieve its password.")
            }
            'Spn' {
                $account = [string]$Check['account']
                $problems = @(foreach ($spn in @($Check['spns'])) {
                        $holders = @(Search-SqlWizardDirectory -Domain $domain -Filter "(servicePrincipalName=$(& $escape ([string]$spn)))" -Property 'sAMAccountName' | ForEach-Object -Process { [string]@($_.sAMAccountName)[0] })
                        if ($holders.Count -eq 0) {
                            "$spn is not registered"
                        }
                        elseif (@($holders | Where-Object -FilterScript { $_ -ine $account }).Count -gt 0) {
                            "$spn is held by $($holders -join ', ')"
                        }
                    })
                if ($problems.Count -gt 0) {
                    return (& $result 'Open' "On $account`: $($problems -join '; ').")
                }
                return (& $result 'Fulfilled' "$account holds $(@($Check['spns']) -join ', ').")
            }
            default {
                return (& $result 'Error' "The direct channel has no check of the kind '$($Check['kind'])'.")
            }
        }
    }
    catch {
        & $result 'Error' "AD could not be asked: $($_.Exception.Message)"
    }
}
