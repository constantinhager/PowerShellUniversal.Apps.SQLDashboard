function Get-SqlStepSpnRequired {
    <#
    .SYNOPSIS
        Returns the service principal names the instance needs on this node.

    .DESCRIPTION
        Derives them from the node name, the domain, the instance name, and
        the TCP port, so the check needs no installed instance: the default
        instance needs MSSQLSvc/<fqdn> and MSSQLSvc/<fqdn>:<port>, a named
        instance MSSQLSvc/<fqdn>:<instance> and MSSQLSvc/<fqdn>:<port>.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlStepSpnRequired -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $fqdn = "$($Context.ComputerName).$($Context.Settings['domain'])"
    $instanceName = [string]$Context.Settings['instanceName']
    if ([string]::IsNullOrWhiteSpace($instanceName) -or $instanceName -eq 'MSSQLSERVER') {
        "MSSQLSvc/$fqdn"
    }
    else {
        "MSSQLSvc/$fqdn`:$instanceName"
    }
    $port = [string]$Context.Settings['tcpPort']
    if ($port -and $port -ne '0') {
        "MSSQLSvc/$fqdn`:$port"
    }
}

function Get-SqlStepSpnAccountName {
    <#
    .SYNOPSIS
        Returns the sAMAccountName that should hold the SPNs of the instance.

    .DESCRIPTION
        A gMSA or a domain user registers the SPNs on itself; a virtual
        account on the node's computer account.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlStepSpnAccountName -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $account = $Context.Settings['engineAccount']
    if ($account -is [System.Collections.IDictionary] -and $account['type'] -cin 'Gmsa', 'DomainUser' -and $account['name']) {
        return ([string]$account['name'] -split '\\')[-1]
    }
    "$($Context.ComputerName)$"
}

function Get-SqlStepSpnHolder {
    <#
    .SYNOPSIS
        Returns the sAMAccountName of every AD account that holds a service principal name.

    .DESCRIPTION
        Searches the domain of the definition over LDAP from the run host.
        Any domain account may read servicePrincipalName, so the search
        needs no extra rights.

    .PARAMETER Context
        Run context of the node.

    .PARAMETER Spn
        Service principal name to look for.

    .EXAMPLE
        Get-SqlStepSpnHolder -Context $Context -Spn 'MSSQLSvc/SQL01.contoso.com:1433'
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [string]
        $Spn
    )

    foreach ($entry in @(Search-SqlInstallDirectory -Context $Context -Filter "(servicePrincipalName=$(ConvertTo-SqlInstallLdapValue -Value $Spn))" -Property 'sAMAccountName')) {
        [string]@($entry.sAMAccountName)[0]
    }
}

function Get-SqlStepSpnState {
    <#
    .SYNOPSIS
        Returns each required SPN with the account that should hold it and the accounts that do.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlStepSpnState -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $account = Get-SqlStepSpnAccountName -Context $Context
    foreach ($spn in @(Get-SqlStepSpnRequired -Context $Context)) {
        $holders = @(Get-SqlStepSpnHolder -Context $Context -Spn $spn | Where-Object -FilterScript { $_ })
        [pscustomobject]@{
            PSTypeName = 'SqlInstall.SpnState'
            Spn        = $spn
            Account    = $account
            IsSet      = @($holders | Where-Object -FilterScript { $_ -ieq $account }).Count -gt 0
            Conflicts  = [string[]]@($holders | Where-Object -FilterScript { $_ -ine $account })
        }
    }
}

function Test-SqlStepSpnApplicable {
    <#
    .SYNOPSIS
        Applies when the definition asks to register service principal names.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepSpnApplicable -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $Context.Settings['registerSpn'] -eq $true
}

function Test-SqlStepSpn {
    <#
    .SYNOPSIS
        Tests that the right account holds every required SPN and no other account holds one.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepSpn -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    @(Get-SqlStepSpnState -Context $Context | Where-Object -FilterScript { -not $_.IsSet -or $_.Conflicts.Count -gt 0 }).Count -eq 0
}

function Get-SqlStepSpnRequest {
    <#
    .SYNOPSIS
        Words the request for the AD team from the SPNs that are missing.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlStepSpnRequest -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $states = @(Get-SqlStepSpnState -Context $Context | Where-Object -FilterScript { -not $_.IsSet -or $_.Conflicts.Count -gt 0 })
    if ($states.Count -eq 0) {
        return ''
    }
    $text = "Register $(($states.Spn) -join ' and ') on $($states[0].Account)."
    foreach ($state in @($states | Where-Object -FilterScript { $_.Conflicts.Count -gt 0 })) {
        $text += " $($state.Spn) is registered on $($state.Conflicts -join ', ') and must move."
    }
    $text
}

function Set-SqlStepSpn {
    <#
    .SYNOPSIS
        Registers the missing service principal names on the account of the instance.

    .DESCRIPTION
        Adds each missing SPN to servicePrincipalName of the account over
        LDAP from the run host. An SPN that another account holds is never
        removed from that account: the step fails with the account and the
        setspn -D and -S commands, because Kerberos would issue tickets for
        the holder, so Windows logins to the instance fail with "Cannot
        generate SSPI context". When AD refuses the change, the step returns
        a warning with the setspn commands, because Windows logins still
        work over NTLM, and names Handoff for the team AD as the remedy.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Set-SqlStepSpn -Context $Context
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $states = @(Get-SqlStepSpnState -Context $Context)
    $conflicts = @($states | Where-Object -FilterScript { $_.Conflicts.Count -gt 0 })
    if ($conflicts.Count -gt 0) {
        $commands = foreach ($state in $conflicts) {
            foreach ($holder in $state.Conflicts) {
                "setspn -D $($state.Spn) $holder"
            }
            "setspn -S $($state.Spn) $($state.Account)"
        }
        $found = ($conflicts | ForEach-Object -Process { "$($_.Spn) is registered on $($_.Conflicts -join ', ')" }) -join '; '
        throw "Could not register $($conflicts.Count) SPN(s): $found, so AD refuses it for $($conflicts[0].Account), and Windows logins to the instance fail with 'Cannot generate SSPI context' until it moves. Ask the AD team to run: $(@($commands) -join '; ')"
    }

    $missing = @($states | Where-Object -FilterScript { -not $_.IsSet })
    if ($missing.Count -eq 0) {
        return @{}
    }
    $account = $missing[0].Account
    $found = @(Search-SqlInstallDirectory -Context $Context -Filter "(sAMAccountName=$(ConvertTo-SqlInstallLdapValue -Value $account))")
    if ($found.Count -eq 0) {
        throw "The account $account that should hold the SPNs is not in the domain $($Context.Settings['domain'])."
    }
    $refused = [System.Collections.Generic.List[string]]::new()
    $entry = Get-SqlInstallDirectoryEntry -Context $Context -DistinguishedName $found[0].DistinguishedName
    try {
        foreach ($state in $missing) {
            if (-not $PSCmdlet.ShouldProcess($state.Spn, "Register on $account")) {
                continue
            }
            try {
                $null = $entry.Properties['servicePrincipalName'].Add($state.Spn)
                $entry.CommitChanges()
            }
            catch {
                $entry.RefreshCache()
                Write-PSFMessage -Level Verbose -Message "Registering $($state.Spn) on $account failed: $($_.Exception.Message)" -Tag $Context.ComputerName
                $refused.Add($state.Spn)
            }
        }
    }
    finally {
        $entry.Dispose()
    }
    if ($refused.Count -gt 0) {
        $commands = ($refused | ForEach-Object -Process { "setspn -S $_ $account" }) -join '; '
        return @{ Status = 'Warning'; Message = "Could not register $($refused.Count) SPN(s) on $account. The run identity lacks the rights of the AD team; Windows logins use NTLM until they are registered. Ask the AD team to run: $commands, or set the team AD to Handoff in the profile, so the package carries the request." }
    }
    @{}
}
