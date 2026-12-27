function Get-SqlWizardOwnerTeamRequest {
    <#
    .SYNOPSIS
        Lists what a definition asks of the owner teams whose steps run in the mode Handoff or Verify.

    .DESCRIPTION
        Plan P46. Builds one request per piece of work another team owes:
        for the built-in step GmsaAccount one per gMSA (create it in the
        gMSA OU, or allow the nodes to retrieve its password), for the
        built-in step Spn one per account with its SPNs, derived from the
        node names, the domain, the instance, and the port, and for a
        custom step its RequestTemplate, once or per node by its scope. A
        Handoff request carries the PowerShell lines the team reviews and
        runs with its own rights; a custom step's Request.ps1 template is
        filled by text substitution only (P18): {ComputerName},
        {<parameter>}, and {<setting>} become the value, with single quotes
        doubled, so a template puts them inside single-quoted strings. A
        step in the mode Verify gives an entry without request, which says
        what the run checks. Steps of the team SQL and steps in Execute
        give nothing. A request of a built-in step carries Check, what the
        direct channel asks AD (WP16 slice 3): the gMSA and the node
        accounts allowed to retrieve its password, or the account and its SPNs.

    .PARAMETER Choice
        Step choices from Get-SqlWizardStepChoice; built-in steps and the
        selected custom steps count.

    .PARAMETER Configuration
        Effective configuration of every node, in node order, with
        ComputerName and Settings.

    .PARAMETER RequestScript
        Request.ps1 template text of a custom step, per step name.

    .EXAMPLE
        Get-SqlWizardOwnerTeamRequest -Choice $choices -Configuration $configurations

        Returns, for example, the request to create the gMSA sqlerp01$ for the AD team.
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Choice,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Configuration,

        [Parameter()]
        [AllowNull()]
        [System.Collections.IDictionary]
        $RequestScript
    )

    $configurations = @($Configuration | Where-Object -FilterScript { $null -ne $_ })
    if ($configurations.Count -eq 0) {
        return
    }
    $quote = { param ([string]$Text) "'" + ($Text -replace "'", "''") + "'" }
    $newRequest = {
        param ([object]$Step, [string]$Title, [string[]]$Detail, [string]$Script, [System.Collections.IDictionary]$Check)
        [pscustomobject]@{
            PSTypeName = 'SqlWizard.OwnerTeamRequest'
            Team       = [string]$Step.OwnerTeam
            Step       = [string]$Step.Name
            Mode       = [string]$Step.Mode
            Origin     = [string]$Step.ModeOrigin
            Title      = $Title
            Details    = [string[]]@($Detail | Where-Object -FilterScript { $_ })
            Script     = if ($Step.Mode -ceq 'Handoff') { $Script } else { $null }
            Check      = $Check
        }
    }
    $nodeAccounts = [string[]]@($configurations | ForEach-Object -Process { "$($_.ComputerName)`$" })
    $firstSettings = $configurations[0].Settings
    $domain = [string]$firstSettings['domain']

    foreach ($step in @($Choice | Where-Object -FilterScript { $_ -and $_.OwnerTeam -and $_.OwnerTeam -ine 'SQL' -and $_.Mode -cin 'Handoff', 'Verify' -and ($_.BuiltIn -or $_.Selected) })) {
        if ($step.BuiltIn -and $step.Name -ceq 'GmsaAccount') {
            $gmsaNames = @($configurations | ForEach-Object -Process {
                    foreach ($field in 'engineAccount', 'agentAccount') {
                        $account = $_.Settings[$field]
                        if ($account -is [System.Collections.IDictionary] -and $account['type'] -ceq 'Gmsa' -and $account['name']) {
                            ([string]$account['name'] -split '\\')[-1]
                        }
                    }
                } | Sort-Object -Unique)
            $ou = if ($firstSettings['gmsaOu']) { [string]$firstSettings['gmsaOu'] } else { 'CN=Managed Service Accounts,' + (@($domain.Split('.') | ForEach-Object -Process { "DC=$_" }) -join ',') }
            foreach ($samAccountName in $gmsaNames) {
                $baseName = $samAccountName.TrimEnd('$')
                if ($step.Mode -ceq 'Verify') {
                    & $newRequest $step "No request: the run checks that the gMSA $samAccountName exists and that $($nodeAccounts -join ', ') may retrieve its password." @() $null
                    continue
                }
                $script = @(
                    "# GmsaAccount: the gMSA $samAccountName"
                    "`$nodes = @($((@($nodeAccounts | ForEach-Object -Process { & $quote $_ })) -join ', '))"
                    "`$gmsa = Get-ADServiceAccount -LDAPFilter $(& $quote "(sAMAccountName=$samAccountName)") -Properties 'PrincipalsAllowedToRetrieveManagedPassword'"
                    'if (-not $gmsa) {'
                    "    if (`$PSCmdlet.ShouldProcess($(& $quote $samAccountName), 'Create the gMSA')) {"
                    "        New-ADServiceAccount -Name $(& $quote $baseName) -SamAccountName $(& $quote $samAccountName) -DNSHostName $(& $quote "$baseName.$domain") -Path $(& $quote $ou) -PrincipalsAllowedToRetrieveManagedPassword `$nodes -Enabled `$true"
                    '    }'
                    '}'
                    'else {'
                    '    # Keeps the principals the gMSA has and adds the missing nodes.'
                    '    $allowed = @($gmsa.PrincipalsAllowedToRetrieveManagedPassword)'
                    '    $missing = @($nodes | ForEach-Object -Process { (Get-ADComputer -Identity $_.TrimEnd(''$'')).DistinguishedName } | Where-Object -FilterScript { $_ -notin $allowed })'
                    "    if (`$missing.Count -gt 0 -and `$PSCmdlet.ShouldProcess($(& $quote $samAccountName), 'Allow the missing nodes to retrieve the password')) {"
                    "        Set-ADServiceAccount -Identity $(& $quote $samAccountName) -PrincipalsAllowedToRetrieveManagedPassword (`$allowed + `$missing)"
                    '    }'
                    '}'
                ) -join "`n"
                & $newRequest $step "Create the gMSA $samAccountName" @("OU: $ou", "DNS host name: $baseName.$domain", "Allowed to retrieve the password: $($nodeAccounts -join ', ')", 'If it exists already, only add the nodes that are missing.') $script ([ordered]@{ kind = 'Gmsa'; domain = $domain; samAccountName = $samAccountName; allowed = $nodeAccounts })
            }
            continue
        }

        if ($step.BuiltIn -and $step.Name -ceq 'Spn') {
            $byAccount = [ordered]@{}
            foreach ($configuration in @($configurations | Where-Object -FilterScript { $_.Settings['registerSpn'] -eq $true })) {
                $settings = $configuration.Settings
                $fqdn = "$($configuration.ComputerName).$($settings['domain'])"
                $instanceName = [string]$settings['instanceName']
                $spns = @(
                    if ([string]::IsNullOrWhiteSpace($instanceName) -or $instanceName -eq 'MSSQLSERVER') { "MSSQLSvc/$fqdn" } else { "MSSQLSvc/$fqdn`:$instanceName" }
                    if ($settings['tcpPort'] -and [string]$settings['tcpPort'] -ne '0') { "MSSQLSvc/$fqdn`:$($settings['tcpPort'])" }
                )
                $account = $settings['engineAccount']
                $accountName = if ($account -is [System.Collections.IDictionary] -and $account['type'] -cin 'Gmsa', 'DomainUser' -and $account['name']) { ([string]$account['name'] -split '\\')[-1] } else { "$($configuration.ComputerName)`$" }
                if (-not $byAccount.Contains($accountName)) {
                    $byAccount[$accountName] = [System.Collections.Generic.List[string]]::new()
                }
                foreach ($spn in $spns) {
                    $byAccount[$accountName].Add($spn)
                }
            }
            foreach ($accountName in $byAccount.Keys) {
                $spns = [string[]]$byAccount[$accountName].ToArray()
                if ($step.Mode -ceq 'Verify') {
                    & $newRequest $step "No request: the run checks that $accountName holds $($spns -join ' and ')." @() $null
                    continue
                }
                $script = @(
                    "# Spn: the SPNs on $accountName"
                    "`$account = Get-ADObject -LDAPFilter $(& $quote "(sAMAccountName=$accountName)") -Properties 'servicePrincipalName'"
                    "foreach (`$spn in @($((@($spns | ForEach-Object -Process { & $quote $_ })) -join ', '))) {"
                    "    if (`$spn -notin @(`$account.servicePrincipalName) -and `$PSCmdlet.ShouldProcess(`$spn, $(& $quote "Register on $accountName"))) {"
                    '        Set-ADObject -Identity $account -Add @{ servicePrincipalName = $spn }'
                    '    }'
                    '}'
                ) -join "`n"
                & $newRequest $step "Register the SPNs on $accountName" $spns $script ([ordered]@{ kind = 'Spn'; domain = $domain; account = $accountName; spns = $spns })
            }
            continue
        }

        if ($step.BuiltIn) {
            continue
        }

        # A custom step: its RequestTemplate once, or per node when it runs on every node.
        $manifest = if ($step.PSObject.Properties['Manifest'] -and $step.Manifest -is [System.Collections.IDictionary]) { $step.Manifest } else { @{} }
        $template = [string]$manifest['RequestTemplate']
        $scriptTemplate = if ($null -ne $RequestScript -and $RequestScript.Contains([string]$step.Name)) { [string]$RequestScript[[string]$step.Name] } else { '' }
        $values = if ($step.PSObject.Properties['Values'] -and $step.Values -is [System.Collections.IDictionary]) { $step.Values } else { @{} }
        $targets = if ($step.PSObject.Properties['Scope'] -and $step.Scope -and $step.Scope -cne 'EveryNode') { @($configurations[0]) } else { $configurations }
        foreach ($target in $targets) {
            $fill = {
                param ([string]$Text, [bool]$ForScript)
                # The evaluator below runs in a child scope and reads this flag from here.
                $doubleQuotes = $ForScript
                [regex]::Replace($Text, '\{([A-Za-z][A-Za-z0-9]*)\}', {
                        param ($match)
                        $name = $match.Groups[1].Value
                        $value = if ($name -ceq 'ComputerName') { $target.ComputerName } elseif ($values.Contains($name)) { $values[$name] } elseif ($target.Settings.Contains($name)) { $target.Settings[$name] }
                        if ($null -eq $value -or "$value" -eq '') {
                            return $match.Value
                        }
                        $text = @($value) -join ', '
                        if ($doubleQuotes) { $text -replace "'", "''" } else { $text }
                    })
            }
            $title = if ([string]::IsNullOrWhiteSpace($template)) { "Bring step $($step.Name) into its desired state on $($target.ComputerName)." } else { & $fill $template $false }
            if ($step.Mode -ceq 'Verify') {
                & $newRequest $step "No request: the run checks the step $($step.Name) on $($target.ComputerName)." @() $null
                continue
            }
            $script = if ($scriptTemplate) { "# $($step.Name) on $($target.ComputerName)`n" + (& $fill $scriptTemplate $true).Trim() } else { $null }
            & $newRequest $step $title @() $script
        }
    }
}
