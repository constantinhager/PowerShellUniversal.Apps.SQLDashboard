function Get-SqlStepSpnMissing {
    <#
    .SYNOPSIS
        Returns the required service principal names of the instance that are not registered.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlStepSpnMissing -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $credential = Get-SqlInstallCredentialParameter -Context $Context
    Test-DbaSpn -ComputerName $Context.ComputerName @credential -EnableException |
        Where-Object -FilterScript { $_.InstanceName -eq $Context.Settings['instanceName'] -and -not $_.IsSet }
}

function Get-SqlStepSpnHolder {
    <#
    .SYNOPSIS
        Returns the sAMAccountName of every AD account that holds a service principal name.

    .DESCRIPTION
        Searches the domain of the definition over LDAP, as the run identity
        or with the -Credential of the run. Any domain account may read
        servicePrincipalName, so the search needs no extra rights.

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

    # RFC 4515: escape the characters an LDAP filter value must not hold literally.
    $value = $Spn -replace '\\', '\5c' -replace '\*', '\2a' -replace '\(', '\28' -replace '\)', '\29'
    $path = "LDAP://$($Context.Settings['domain'])"
    $root = if ($Context.Credential) {
        [System.DirectoryServices.DirectoryEntry]::new($path, $Context.Credential.UserName, $Context.Credential.GetNetworkCredential().Password)
    }
    else {
        [System.DirectoryServices.DirectoryEntry]::new($path)
    }
    $searcher = [System.DirectoryServices.DirectorySearcher]::new($root, "(servicePrincipalName=$value)", [string[]]@('sAMAccountName'))
    try {
        foreach ($entry in $searcher.FindAll()) {
            [string]$entry.Properties['samaccountname'][0]
        }
    }
    finally {
        $searcher.Dispose()
        $root.Dispose()
    }
}

function Get-SqlStepSpnAccountName {
    <#
    .SYNOPSIS
        Returns the sAMAccountName that should hold the SPNs of the instance.

    .DESCRIPTION
        A virtual account or a built-in account registers its SPNs on the
        node's computer account; a domain account or gMSA on itself.

    .PARAMETER Context
        Run context of the node.

    .PARAMETER ServiceAccount
        Service account of the instance, as Test-DbaSpn reports it.

    .EXAMPLE
        Get-SqlStepSpnAccountName -Context $Context -ServiceAccount 'CONTOSO\sqldev01$'
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context,

        [Parameter()]
        [AllowEmptyString()]
        [string]
        $ServiceAccount
    )

    if ([string]::IsNullOrWhiteSpace($ServiceAccount) -or $ServiceAccount -match '^(NT Service|NT AUTHORITY)\\' -or $ServiceAccount -in 'LocalSystem', 'LocalService', 'NetworkService') {
        return "$($Context.ComputerName)$"
    }
    ($ServiceAccount -split '\\')[-1]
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
        Tests that every required service principal name is registered.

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

    @(Get-SqlStepSpnMissing -Context $Context).Count -eq 0
}

function Set-SqlStepSpn {
    <#
    .SYNOPSIS
        Registers the missing service principal names.

    .DESCRIPTION
        When an SPN cannot be registered, returns a warning with the setspn
        commands for the AD team instead of failing (spec: Execute where
        possible, otherwise Verify and report). Set-DbaSpn does not throw
        when AD refuses an SPN, for example because another account already
        holds it; it returns IsSet false, so the step reads its result. An
        SPN that another account holds is never removed from that account.
        That case fails the step, with the account and the setspn -D and -S
        commands: Kerberos would issue tickets for the holder, so Windows
        logins to the instance fail with "Cannot generate SSPI context".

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

    $credential = Get-SqlInstallCredentialParameter -Context $Context
    $missing = 0
    $conflicts = [System.Collections.Generic.List[string]]::new()
    $commands = [System.Collections.Generic.List[string]]::new()
    foreach ($spn in Get-SqlStepSpnMissing -Context $Context) {
        if (-not $PSCmdlet.ShouldProcess($spn.RequiredSPN, "Register for $($spn.InstanceServiceAccount)")) {
            continue
        }
        $registered = $false
        try {
            $result = @(Set-DbaSpn -SPN $spn.RequiredSPN -ServiceAccount $spn.InstanceServiceAccount @credential -EnableException -Confirm:$false)
            $registered = $result.Count -gt 0 -and @($result | Where-Object -FilterScript { -not $_.IsSet }).Count -eq 0
        }
        catch {
            Write-PSFMessage -Level Verbose -Message "Set-DbaSpn $($spn.RequiredSPN): $($_.Exception.Message)" -Tag $Context.ComputerName
        }
        if ($registered) {
            continue
        }

        $missing++
        $account = $spn.InstanceServiceAccount
        $owner =Get-SqlStepSpnAccountName -Context $Context -ServiceAccount $spn.InstanceServiceAccount
        $holders = @(try {
                Get-SqlStepSpnHolder -Context $Context -Spn $spn.RequiredSPN | Where-Object -FilterScript { $_ -and $_ -ne $owner }
            }
            catch {
                Write-PSFMessage -Level Verbose -Message "Could not search AD for $($spn.RequiredSPN): $($_.Exception.Message)" -Tag $Context.ComputerName
            })
        foreach ($holder in $holders) {
            $conflicts.Add("$($spn.RequiredSPN) is registered on $holder")
            $commands.Add("setspn -D $($spn.RequiredSPN) $holder")
        }
        $commands.Add("setspn -S $($spn.RequiredSPN) $($spn.InstanceServiceAccount)")
    }

    if ($conflicts.Count -gt 0) {
        # Kerberos then issues tickets for the holder, not for the service account: Windows logins fail with
        # "Cannot generate SSPI context" instead of falling back to NTLM, so the run stops here with the cause.
        throw "Could not register $missing SPN(s): $($conflicts -join '; '), so AD refuses it for $account, and Windows logins to the instance fail with 'Cannot generate SSPI context' until it moves. Ask the AD team to run: $($commands -join '; ')"
    }
    if ($missing -gt 0) {
        return @{ Status = 'Warning'; Message = "Could not register $missing SPN(s). The run identity may lack the rights in AD; Windows logins use NTLM until they are registered. Ask the AD team to run: $($commands -join '; ')" }
    }
    @{}
}
