function Get-SqlWizardAppStepPreview {
    <#
    .SYNOPSIS
        Returns the preview text of one wizard step for the preview panel.

    .DESCRIPTION
        Called from the wizard page; the user comes from the app's $User and
        $Roles. Renders the values of the step from the user's draft as
        PowerShell data, the format of the generated package, followed by
        comment lines that name what the install runs with them. Empty
        values are left out; values computed at run time are named as such.
        A value that cannot be rendered, for example one with a line break,
        is shown as a comment instead of failing the page.

    .PARAMETER DefinitionId
        ID of the install definition.

    .PARAMETER Step
        Wizard step to preview: 1 to 6, or 8.

    .EXAMPLE
        Get-SqlWizardAppStepPreview -DefinitionId $DefinitionId -Step 2

        Returns the Install section with version, edition, and media paths.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $DefinitionId,

        [Parameter(Mandatory)]
        [ValidateSet(1, 2, 3, 4, 5, 6, 8)]
        [int]
        $Step
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $state = Get-SqlWizardDraftState -Context $context -DefinitionId $DefinitionId
    $answers = $state.Answers

    $section = [ordered]@{}
    $add = {
        param ($Name, $Value)
        if ($null -ne $Value -and -not ($Value -is [string] -and $Value.Length -eq 0)) {
            $section[$Name] = $Value
        }
    }

    $engine = $answers['engineAccount']
    $instanceName = if ($answers['instanceName']) { [string]$answers['instanceName'] } else { 'MSSQLSERVER' }
    switch ($Step) {
        1 {
            $title = 'Definition'
            & $add 'Topology' $state.Topology
            & $add 'Domain' $answers['domain']
            & $add 'Nodes' @(foreach ($node in $state.Nodes) {
                    $entry = [ordered]@{ ComputerName = $node['ComputerName'] }
                    if ($null -ne $node['MemoryGB']) { $entry.MemoryGB = $node['MemoryGB'] }
                    if ($null -ne $node['LogicalCores']) { $entry.LogicalCores = $node['LogicalCores'] }
                    $entry
                })
            $comments = @('# Every node gets the same instance; each node is installed on its own.')
        }
        2 {
            $title = 'Install'
            & $add 'Version' $state.SqlVersion
            & $add 'Edition' $answers['edition']
            & $add 'Path' $answers['mediaPath']
            & $add 'UpdateSourcePath' $answers['updatePath']
            & $add 'ProductIdSecret' $answers['productKeySecret']
            $comments = @('# Runs: SQL Server setup.exe with a configuration file,', '#       as SYSTEM in a scheduled task on the node.', '# The run host resolves the product key secret.')
        }
        3 {
            $title = 'Install'
            & $add 'Feature' @($answers['features'])
            & $add 'InstanceName' $instanceName
            & $add 'SqlCollation' $answers['collation']
            $comments = @('# Setup options: FEATURES, INSTANCENAME, SQLCOLLATION.')
        }
        4 {
            $title = 'Accounts'
            $type = if ($engine -is [System.Collections.IDictionary]) { $engine['type'] }
            & $add 'Type' $type
            if ($type -eq 'Virtual') {
                $suffix = if ($instanceName -eq 'MSSQLSERVER') { @('MSSQLSERVER', 'SQLSERVERAGENT') } else { @("MSSQL`$$instanceName", "SQLAgent`$$instanceName") }
                & $add 'Engine' "NT Service\$($suffix[0])"
                & $add 'Agent' "NT Service\$($suffix[1])"
            }
            else {
                foreach ($service in @(@{ Name = 'Engine'; Key = 'engineAccount' }, @{ Name = 'Agent'; Key = 'agentAccount' })) {
                    $account = $answers[$service.Key]
                    if ($account -is [System.Collections.IDictionary]) {
                        & $add $service.Name $account['name']
                        & $add "$($service.Name)PasswordSecret" $account['secretName']
                    }
                }
            }
            & $add 'SecurityMode' $answers['authenticationMode']
            if ($answers['authenticationMode'] -eq 'Mixed') {
                & $add 'SaPasswordSecret' $answers['saSecretName']
            }
            & $add 'SysAdminAccounts' @($answers['sysadminGroups'] | Where-Object -FilterScript { $_ })
            $comments = switch ($type) {
                'Virtual' { @('# No service account passwords: setup uses', '# virtual accounts. Not offered for FCI or AG.') }
                'Gmsa' { @('# No password: the node retrieves the gMSA password.', '# PreInstall tests the retrieval as the computer.') }
                default { @('# Passwords come from the secrets on the run host;', '# they are never stored in the package.') }
            }
        }
        5 {
            $title = 'Storage'
            & $add 'DataPath' $answers['dataPath']
            & $add 'LogPath' $answers['logPath']
            & $add 'TempDbPath' $answers['tempDbPath']
            & $add 'BackupPath' $answers['backupPath']
            & $add 'CheckAllocationUnit' $answers['checkAllocationUnit']
            $comments = @('# Checks: Test-DbaDiskAllocation (read-only);', '#         never formats a volume.')
        }
        6 {
            $title = 'Network'
            & $add 'TcpPort' $answers['tcpPort']
            & $add 'FirewallRule' $answers['openFirewall']
            & $add 'RegisterSpn' $answers['registerSpn']
            & $add 'CertificateThumbprint' $answers['tlsThumbprint']
            $comments = @('# Runs: Set-DbaTcpPort, New-DbaFirewallRule,', '#       Set-DbaNetworkCertificate, Set-DbaSpn', '# Verify: Test-DbaSpn (read-only)')
        }
        8 {
            $title = 'PostInstall'
            foreach ($field in @(
                    @{ Name = 'MaxMemoryMB'; Key = 'maxMemoryMB'; Computed = $true }
                    @{ Name = 'MaxDop'; Key = 'maxDop'; Computed = $true }
                    @{ Name = 'CostThreshold'; Key = 'costThreshold' }
                    @{ Name = 'TempDbFiles'; Key = 'tempDbFileCount'; Computed = $true }
                    @{ Name = 'TempDbSizeMB'; Key = 'tempDbFileSizeMB' }
                    @{ Name = 'ErrorLogs'; Key = 'errorLogCount' }
                )) {
                $value = $answers[$field.Key]
                if ($null -ne $value) {
                    & $add $field.Name $value
                }
                elseif ($field.Computed) {
                    & $add $field.Name 'computed at run time'
                }
            }
            & $add 'Tooling' @($answers['optionalTools'] | Where-Object -FilterScript { $_ })
            $comments = @('# Runs: Set-DbaMaxMemory, Set-DbaMaxDop,', '#       Set-DbaSpConfigure, Set-DbaErrorLogConfig,', '#       Install-DbaMaintenanceSolution, ...')
        }
    }

    try {
        $body = ConvertTo-SqlWizardPsd1 -InputObject @{ $title = $section }
    }
    catch {
        $body = "# The preview cannot show a value: $($_.Exception.Message)"
    }
    (@($body.TrimEnd()) + $comments) -join "`n"
}
