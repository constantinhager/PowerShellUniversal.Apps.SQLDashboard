function Get-SqlStepGmsaAccountOu {
    <#
    .SYNOPSIS
        Returns the OU that receives a new gMSA.

    .DESCRIPTION
        The setting gmsaOu, or the Managed Service Accounts container of the
        domain when it is empty.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlStepGmsaAccountOu -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $ou = [string]$Context.Settings['gmsaOu']
    if ([string]::IsNullOrWhiteSpace($ou)) {
        return "CN=Managed Service Accounts,$(Get-SqlInstallDomainPath -Domain $Context.Settings['domain'])"
    }
    $ou.Trim()
}

function Get-SqlStepGmsaAccountState {
    <#
    .SYNOPSIS
        Returns, per gMSA of the definition, whether it exists and which nodes may not retrieve its password.

    .DESCRIPTION
        Reads the gMSA and the computer accounts of every node of the
        package over LDAP from the run host. A node may retrieve the
        password when its computer account, or a group it belongs to, also
        through nested groups, is allowed in msDS-GroupMSAMembership.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlStepGmsaAccountState -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $domain = [string]$Context.Settings['domain']
    $computers = [ordered]@{}
    foreach ($nodeName in @($Context.NodeNames)) {
        $found = @(Search-SqlInstallDirectory -Context $Context -Filter "(&(objectCategory=computer)(sAMAccountName=$(ConvertTo-SqlInstallLdapValue -Value "$nodeName`$")))" -Property 'objectSid')
        if ($found.Count -eq 0) {
            throw "The computer account $nodeName`$ is not in the domain $domain. Join the node to the domain first."
        }
        $computers[$nodeName] = [pscustomobject]@{
            Sid               = [System.Security.Principal.SecurityIdentifier]::new([byte[]]$found[0].objectSid[0], 0)
            DistinguishedName = $found[0].DistinguishedName
        }
    }

    foreach ($gmsaName in @(Get-SqlInstallGmsaName -Context $Context)) {
        $samAccountName = ($gmsaName -split '\\')[-1]
        $found = @(Search-SqlInstallDirectory -Context $Context -Filter "(&(objectClass=msDS-GroupManagedServiceAccount)(sAMAccountName=$(ConvertTo-SqlInstallLdapValue -Value $samAccountName)))" -Property 'msDS-GroupMSAMembership')
        $missingNodes = [System.Collections.Generic.List[string]]::new()
        if ($found.Count -eq 0) {
            foreach ($nodeName in $computers.Keys) {
                $missingNodes.Add($nodeName)
            }
        }
        else {
            $allowed = @()
            $membership = @($found[0].'msDS-GroupMSAMembership')
            if ($membership.Count -gt 0 -and $membership[0] -is [byte[]]) {
                $descriptor = [System.Security.AccessControl.RawSecurityDescriptor]::new([byte[]]$membership[0], 0)
                $allowed = @($descriptor.DiscretionaryAcl | Where-Object -FilterScript { $_.AceType -eq [System.Security.AccessControl.AceType]::AccessAllowed } | ForEach-Object -Process { $_.SecurityIdentifier })
            }
            foreach ($nodeName in $computers.Keys) {
                $computer = $computers[$nodeName]
                $isAllowed = $allowed -contains $computer.Sid
                foreach ($allowedSid in @($allowed | Where-Object -FilterScript { $_ -ne $computer.Sid })) {
                    if ($isAllowed) {
                        break
                    }
                    # A group: the node may retrieve the password when its computer account is a member, also through nested groups.
                    $group = @(Search-SqlInstallDirectory -Context $Context -Filter "(&(objectCategory=group)(objectSid=$($allowedSid.Value)))")
                    if ($group.Count -gt 0) {
                        $inGroup = @(Search-SqlInstallDirectory -Context $Context -Filter "(&(objectSid=$($computer.Sid.Value))(memberOf:1.2.840.113556.1.4.1941:=$(ConvertTo-SqlInstallLdapValue -Value $group[0].DistinguishedName)))")
                        $isAllowed = $inGroup.Count -gt 0
                    }
                }
                if (-not $isAllowed) {
                    $missingNodes.Add($nodeName)
                }
            }
        }
        [pscustomobject]@{
            PSTypeName        = 'SqlInstall.GmsaAccountState'
            Name              = $gmsaName
            SamAccountName    = $samAccountName
            Exists            = $found.Count -gt 0
            DistinguishedName = if ($found.Count -gt 0) { $found[0].DistinguishedName } else { $null }
            MissingNodes      = [string[]]$missingNodes.ToArray()
            MissingNodePaths  = [string[]]@($missingNodes | ForEach-Object -Process { $computers[$_].DistinguishedName })
        }
    }
}

function Test-SqlStepGmsaAccountApplicable {
    <#
    .SYNOPSIS
        Applies when the engine or agent account is a gMSA.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepGmsaAccountApplicable -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    @(Get-SqlInstallGmsaName -Context $Context).Count -gt 0
}

function Test-SqlStepGmsaAccount {
    <#
    .SYNOPSIS
        Tests that every gMSA exists and that every node may retrieve its password.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepGmsaAccount -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    @(Get-SqlStepGmsaAccountState -Context $Context | Where-Object -FilterScript { -not $_.Exists -or $_.MissingNodes.Count -gt 0 }).Count -eq 0
}

function Get-SqlStepGmsaAccountRequest {
    <#
    .SYNOPSIS
        Words the request for the AD team from the gMSAs and nodes that are missing.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlStepGmsaAccountRequest -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $ou = Get-SqlStepGmsaAccountOu -Context $Context
    $parts = foreach ($state in @(Get-SqlStepGmsaAccountState -Context $Context)) {
        $nodes = ($state.MissingNodes | ForEach-Object -Process { "$_`$" }) -join ', '
        if (-not $state.Exists) {
            "create the gMSA $($state.SamAccountName) in $ou and allow $nodes to retrieve its password"
        }
        elseif ($state.MissingNodes.Count -gt 0) {
            "allow $nodes to retrieve the password of the gMSA $($state.SamAccountName)"
        }
    }
    if (@($parts).Count -eq 0) {
        return ''
    }
    "$((@($parts) -join '; ').Substring(0, 1).ToUpperInvariant())$((@($parts) -join '; ').Substring(1))."
}

function Set-SqlStepGmsaAccount {
    <#
    .SYNOPSIS
        Creates the missing gMSAs and allows the missing nodes to retrieve their passwords.

    .DESCRIPTION
        Uses the Active Directory module of the run host, as the run
        identity or with the -Credential of the run. A new gMSA goes to the
        gMSA OU with the DNS host name <name>.<domain>; an existing one
        keeps the principals it has and gains the missing nodes. Waits up to
        a minute until LDAP shows the change, because another domain
        controller may answer the next test.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Set-SqlStepGmsaAccount -Context $Context
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    if (-not (Get-Module -Name 'ActiveDirectory' -ListAvailable)) {
        throw 'The run host needs the Active Directory module (RSAT-AD-PowerShell) to create gMSAs in the mode Execute. Install it on the run host, or set the team AD to Handoff in the profile, so the package carries a request and a script for the AD team.'
    }
    Import-Module -Name 'ActiveDirectory' -ErrorAction Stop -Verbose:$false
    $domain = [string]$Context.Settings['domain']
    $adParameters = @{ Server = $domain; ErrorAction = 'Stop' }
    if ($Context.Credential) {
        $adParameters['Credential'] = $Context.Credential
    }
    $ou = Get-SqlStepGmsaAccountOu -Context $Context
    $changes = [System.Collections.Generic.List[string]]::new()
    foreach ($state in @(Get-SqlStepGmsaAccountState -Context $Context | Where-Object -FilterScript { -not $_.Exists -or $_.MissingNodes.Count -gt 0 })) {
        $baseName = $state.SamAccountName.TrimEnd('$')
        $nodes = ($state.MissingNodes | ForEach-Object -Process { "$_`$" }) -join ', '
        if (-not $state.Exists) {
            if ($PSCmdlet.ShouldProcess($state.SamAccountName, "Create the gMSA in $ou for $nodes")) {
                New-ADServiceAccount -Name $baseName -SamAccountName $state.SamAccountName -DNSHostName "$baseName.$domain" -Path $ou -PrincipalsAllowedToRetrieveManagedPassword $state.MissingNodePaths -Enabled $true @adParameters
                $changes.Add("created the gMSA $($state.SamAccountName) in $ou for $nodes")
            }
        }
        elseif ($PSCmdlet.ShouldProcess($state.SamAccountName, "Allow $nodes to retrieve the password")) {
            $current = @((Get-ADServiceAccount -Identity $state.SamAccountName -Properties 'PrincipalsAllowedToRetrieveManagedPassword' @adParameters).PrincipalsAllowedToRetrieveManagedPassword)
            Set-ADServiceAccount -Identity $state.SamAccountName -PrincipalsAllowedToRetrieveManagedPassword (@($current) + @($state.MissingNodePaths)) @adParameters
            $changes.Add("allowed $nodes to retrieve the password of $($state.SamAccountName)")
        }
    }
    for ($attempt = 0; $attempt -lt 12 -and -not (Test-SqlStepGmsaAccount -Context $Context); $attempt++) {
        Start-Sleep -Seconds 5
    }
    @{ Message = "The run $($changes -join '; ')." }
}
