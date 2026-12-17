function Get-SqlWizardAppSpnCheck {
    <#
    .SYNOPSIS
        Checks in AD which account holds each service principal name the install will register.

    .DESCRIPTION
        Called from step 6 of the wizard page; the user comes from the app's
        $User and $Roles. For every node it builds the two SPNs of the
        instance, MSSQLSvc/<node>.<domain>:<port> and MSSQLSvc/<node>.<domain>
        for a default instance or MSSQLSvc/<node>.<domain>:<instance> for a
        named one, and looks up in AD which account holds each. An SPN that
        another account holds stops the install at its Spn step: AD refuses
        a duplicate, and Kerberos would issue tickets for the holder, so
        Windows logins to the instance fail. The check shows it before the
        install, with the setspn commands for the AD team. Nothing is
        changed in AD. The check runs as the PSU service account over LDAP.
        Only an Administrator or an Author of at least one customer may run
        it.

    .PARAMETER Domain
        DNS domain of the nodes.

    .PARAMETER ComputerName
        NetBIOS names of the nodes.

    .PARAMETER InstanceName
        Instance name; MSSQLSERVER for the default instance.

    .PARAMETER TcpPort
        Static TCP port of the instance.

    .PARAMETER EngineAccount
        Engine service account of the definition, a dictionary with type
        (Gmsa, DomainUser, or Virtual) and name. A virtual account registers
        its SPNs on the computer account of the node.

    .EXAMPLE
        Get-SqlWizardAppSpnCheck -Domain 'contoso.com' -ComputerName 'SQL01' -InstanceName 'MSSQLSERVER' -TcpPort 1433 -EngineAccount @{ type = 'Gmsa'; name = 'CONTOSO\sqldev01$' }

        Returns one row per SPN with Status Free, Registered, or Conflict.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [string]
        $Domain,

        [Parameter(Mandatory)]
        [string[]]
        $ComputerName,

        [Parameter(Mandatory)]
        [string]
        $InstanceName,

        [Parameter(Mandatory)]
        [int]
        $TcpPort,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $EngineAccount
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $context.IsAdministrator -and -not (@(Get-SqlWizardCustomer -Context $context) | Where-Object -FilterScript { $_.Permission -eq 'Author' })) {
        throw [System.UnauthorizedAccessException]::new('Only an Author of a customer can check SPNs in AD.')
    }

    $Domain = $Domain.Trim()
    foreach ($check in @(
            @{ Kind = 'DomainName'; Value = $Domain; Label = 'Domain' }
            @{ Kind = 'InstanceName'; Value = $InstanceName; Label = 'Instance name' }
            @{ Kind = 'TcpPort'; Value = $TcpPort; Label = 'TCP port' }
        )) {
        $valueError = Test-SqlWizardValue -Kind $check.Kind -Value $check.Value
        if ($valueError) {
            throw [System.ArgumentException]::new("$($check.Label): $valueError")
        }
    }
    foreach ($name in $ComputerName) {
        $nameError = Test-SqlWizardValue -Kind ComputerName -Value $name
        if ($nameError) {
            throw [System.ArgumentException]::new("Computer name: $nameError")
        }
    }

    $isVirtual = [string]$EngineAccount['type'] -eq 'Virtual' -or [string]::IsNullOrWhiteSpace([string]$EngineAccount['name'])
    foreach ($name in $ComputerName) {
        $hostName = "$name.$Domain"
        $account = if ($isVirtual) { "$name`$" } else { ([string]$EngineAccount['name'] -split '\\')[-1] }
        $accountLabel = if ($isVirtual) { "$name`$ (computer account)" } else { [string]$EngineAccount['name'] }
        $instanceSpn = if ($InstanceName -eq 'MSSQLSERVER') { "MSSQLSvc/$hostName" } else { "MSSQLSvc/$($hostName):$InstanceName" }
        foreach ($spn in @("MSSQLSvc/$($hostName):$TcpPort", $instanceSpn)) {
            try {
                $holders = @(Find-SqlWizardSpnHolder -Domain $Domain -Spn $spn | Where-Object -FilterScript { $_ })
            }
            catch {
                throw [System.InvalidOperationException]::new("AD cannot be searched from the PSU host for $Domain, so the SPNs are checked during the install: $($_.Exception.Message)")
            }
            $others = @($holders | Where-Object -FilterScript { $_ -ne $account })
            $status = if ($others.Count -gt 0) { 'Conflict' } elseif ($holders.Count -gt 0) { 'Registered' } else { 'Free' }
            [pscustomobject]@{
                PSTypeName   = 'SqlWizard.SpnCheck'
                ComputerName = $name
                Spn          = $spn
                Account      = $accountLabel
                Holder       = @($holders)
                Status       = $status
                Command      = @(foreach ($other in $others) { "setspn -D $spn $other" })
            }
        }
    }
    Write-PSFMessage -Level Verbose -Message "$($context.UserName) checked the SPNs of $($ComputerName -join ', ') in $Domain." -Tag 'Spn' -Data @{ Domain = $Domain; ComputerName = $ComputerName; UserName = $context.UserName }
}
