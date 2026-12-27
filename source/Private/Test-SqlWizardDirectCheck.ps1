function Test-SqlWizardDirectCheck {
    <#
    .SYNOPSIS
        Asks Active Directory whether the work of one owner team request is done.

    .DESCRIPTION
        Phase 2 plan P23, WP16 slice 3: the direct channel runs only checks
        that ship with the app, read-only and with the ActiveDirectory
        module as the PSU service account; no step code runs in PSU (P18).
        A Gmsa check needs the gMSA and every node account it names among
        the principals allowed to retrieve its password. A Spn check needs
        every SPN registered on the named account and on no other. Returns
        Outcome Fulfilled, Open (with what is missing), or Error (AD could
        not be asked, for example without the module or without access).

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
    $server = @{}
    if ($Check['domain']) {
        $server['Server'] = [string]$Check['domain']
    }

    try {
        if (-not (Get-Command -Name 'Get-ADServiceAccount' -ErrorAction SilentlyContinue)) {
            Import-Module -Name 'ActiveDirectory' -ErrorAction Stop -Verbose:$false
        }
        switch ([string]$Check['kind']) {
            'Gmsa' {
                $samAccountName = [string]$Check['samAccountName']
                $gmsa = @(Get-ADServiceAccount -LDAPFilter "(sAMAccountName=$(& $escape $samAccountName))" -Properties 'PrincipalsAllowedToRetrieveManagedPassword' @server -ErrorAction Stop)
                if ($gmsa.Count -eq 0) {
                    return (& $result 'Open' "The gMSA $samAccountName does not exist.")
                }
                $allowed = @($gmsa[0].PrincipalsAllowedToRetrieveManagedPassword | ForEach-Object -Process { [string]$_ })
                $missing = @(foreach ($nodeAccount in @($Check['allowed'])) {
                        $computer = @(Get-ADComputer -LDAPFilter "(sAMAccountName=$(& $escape ([string]$nodeAccount)))" @server -ErrorAction Stop)
                        if ($computer.Count -eq 0) {
                            "$nodeAccount (no such computer)"
                        }
                        elseif ([string]$computer[0].DistinguishedName -notin $allowed) {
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
                        $holders = @(Get-ADObject -LDAPFilter "(servicePrincipalName=$(& $escape ([string]$spn)))" -Properties 'sAMAccountName' @server -ErrorAction Stop)
                        if ($holders.Count -eq 0) {
                            "$spn is not registered"
                        }
                        elseif (@($holders | Where-Object -FilterScript { [string]$_.sAMAccountName -ine $account }).Count -gt 0) {
                            "$spn is held by $(@($holders.sAMAccountName) -join ', ')"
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
