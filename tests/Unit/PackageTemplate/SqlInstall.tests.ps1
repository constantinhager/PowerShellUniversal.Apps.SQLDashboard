BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath 'SqlInstallTestHelper.ps1')
    Import-SqlInstallTestStub
}

AfterAll {
    Remove-Module -Name 'SqlInstall', 'SqlInstallTestStub', $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The generator needs the bundled native SQLite library, the Windows x64 build.
Describe 'SqlInstall orchestrator' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:packagePath = New-SqlInstallTestPackage -Path (Join-Path -Path $TestDrive -ChildPath 'fixture')
        Import-Module -Name (Join-Path -Path $script:packagePath -ChildPath 'Modules\SqlInstall\SqlInstall.psd1') -Force -ErrorAction Stop
    }

    Context 'Import-SqlInstallPackage' {
        It 'Reads the generated package with the steps in run order' {
            $package = Import-SqlInstallPackage -Path $script:packagePath

            $package.Definition.DefinitionName | Should -BeExactly 'Orchestrated'
            $package.Nodes.Count | Should -Be 1
            $package.Nodes[0].Settings.tcpPort | Should -Be 1433
            $package.RequiredModules.dbatools | Should -Not -BeNullOrEmpty
            $package.Steps.Name | Should -Be @('Prerequisite', 'AdPowerShell', 'GmsaAccount', 'GmsaRetrieval', 'Spn', 'InstallMedia', 'AllocationUnit', 'PowerPlan', 'Instance', 'Network', 'TlsCertificate', 'ResourceSetting', 'ErrorLog', 'ServiceRestart', 'OptionalTool', 'ManagementStudio')
        }

        It 'Refuses a package whose <Name>' -ForEach @(
            @{ Name = 'node file was changed'; Change = { param ($Path) Add-Content -LiteralPath (Join-Path -Path $Path -ChildPath 'Nodes\SQLN1.psd1') -Value '# edited' } }
            @{ Name = 'step script was changed'; Change = { param ($Path) Add-Content -LiteralPath (Join-Path -Path $Path -ChildPath 'Steps\Spn\Spn.ps1') -Value 'Remove-Item C:\ -Recurse' } }
            @{ Name = 'folder got an extra file'; Change = { param ($Path) Set-Content -LiteralPath (Join-Path -Path $Path -ChildPath 'Steps\Evil.ps1') -Value 'x' } }
        ) {
            $copy = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
            Copy-Item -LiteralPath $script:packagePath -Destination $copy -Recurse
            & $Change $copy

            { Import-SqlInstallPackage -Path $copy } | Should -Throw '*differs from its manifest*'
        }
    }

    Context 'Get-SqlInstallStep' {
        BeforeEach {
            $script:stepsPath = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
            Copy-Item -LiteralPath (Join-Path -Path $script:packagePath -ChildPath 'Steps\ErrorLog') -Destination (Join-Path -Path $script:stepsPath -ChildPath 'ErrorLog') -Recurse
            $script:manifestPath = Join-Path -Path $script:stepsPath -ChildPath 'ErrorLog\step.psd1'
        }

        It 'Refuses a manifest with <Name>' -ForEach @(
            @{ Name = 'Idempotent set to false'; Find = 'Idempotent     = $true'; Replace = 'Idempotent     = $false'; Message = '*not marked idempotent*' }
            @{ Name = 'an unknown phase'; Find = "Phase          = 'PostInstall'"; Replace = "Phase          = 'Later'"; Message = '*unknown phase*' }
            @{ Name = 'a name other than its folder'; Find = "Name           = 'ErrorLog'"; Replace = "Name           = 'Other'"; Message = '*equal to its folder name*' }
            @{ Name = 'an unknown scope'; Find = "Scope          = 'EveryNode'"; Replace = "Scope          = 'Somewhere'"; Message = '*unknown scope*' }
            @{ Name = 'a dependency the package lacks'; Find = 'Idempotent     = $true'; Replace = ('Idempotent     = $true' + "`r`n    DependsOn      = @('Nothing')"); Message = "*needs the step 'Nothing', and the package does not have it*" }
        ) {
            (Get-Content -LiteralPath $script:manifestPath -Raw).Replace($Find, $Replace) | Set-Content -LiteralPath $script:manifestPath

            { Get-SqlInstallStep -Path $script:stepsPath -Topology Standalone } | Should -Throw $Message
        }

        It 'Refuses a step without Test and Set functions' {
            $folder = Join-Path -Path $script:stepsPath -ChildPath 'Unknown'
            $null = New-Item -Path $folder -ItemType Directory
            (Get-Content -LiteralPath $script:manifestPath -Raw).Replace("'ErrorLog'", "'Unknown'") | Set-Content -LiteralPath (Join-Path -Path $folder -ChildPath 'step.psd1')

            { Get-SqlInstallStep -Path $script:stepsPath -Topology Standalone } | Should -Throw '*does not define the function Test-SqlStepUnknown*'
        }

        It 'Runs a built-in step as Execute without parameters, on every node' {
            $step = Get-SqlInstallStep -Path $script:stepsPath -Topology Standalone

            $step.Mode | Should -Be 'Execute'
            $step.Parameters.Count | Should -Be 0
            $step.Scope | Should -Be 'EveryNode'
            $step.OwnerTeam | Should -Be 'SQL'
        }

        It 'Takes the mode and the values of a chosen step' {
            (Get-Content -LiteralPath $script:manifestPath -Raw).Replace("ExecutionModes = @('Execute')", "ExecutionModes = @('Execute', 'Verify')") | Set-Content -LiteralPath $script:manifestPath

            $step = Get-SqlInstallStep -Path $script:stepsPath -Topology Standalone -CustomStep @{ ErrorLog = @{ Mode = 'Verify'; Parameters = @{ Text = 'hi' } } }

            $step.Mode | Should -Be 'Verify'
            $step.Parameters['Text'] | Should -Be 'hi'
        }

        It 'Refuses <Name>' -ForEach @(
            @{ Name = 'a mode the step does not offer'; Choice = @{ ErrorLog = @{ Mode = 'Handoff' } }; Message = "*chosen in the mode 'Handoff', and it offers only Execute*" }
            @{ Name = 'a chosen step the package lacks'; Choice = @{ Missing = @{ Mode = 'Execute' } }; Message = "*chooses the custom step 'Missing', and the package has no such step*" }
        ) {
            { Get-SqlInstallStep -Path $script:stepsPath -Topology Standalone -CustomStep $Choice } | Should -Throw $Message
        }

        It 'Refuses a dependency that runs later' {
            $later = Join-Path -Path $script:stepsPath -ChildPath 'Later'
            $null = New-Item -Path $later -ItemType Directory
            (Get-Content -LiteralPath $script:manifestPath -Raw).Replace("'ErrorLog'", "'Later'").Replace("Phase          = 'PostInstall'", "Phase          = 'Validate'") | Set-Content -LiteralPath (Join-Path -Path $later -ChildPath 'step.psd1')
            (Get-Content -LiteralPath $script:manifestPath -Raw).Replace('Idempotent     = $true', ('Idempotent     = $true' + "`r`n    DependsOn      = @('Later')")) | Set-Content -LiteralPath $script:manifestPath
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                function script:Test-SqlStepLater { $true }
                function script:Set-SqlStepLater { @{} }
            }
            try {
                { Get-SqlInstallStep -Path $script:stepsPath -Topology Standalone } | Should -Throw "*'ErrorLog' needs the step 'Later', which runs after it*"
            }
            finally {
                InModuleScope -ModuleName 'SqlInstall' -ScriptBlock { Remove-Item -Path 'function:Test-SqlStepLater', 'function:Set-SqlStepLater' -ErrorAction SilentlyContinue }
            }
        }

        It 'Runs every step of a team in the mode the profiles set for it, and the SQL team always in Execute' {
            Copy-Item -LiteralPath (Join-Path -Path $script:packagePath -ChildPath 'Steps\GmsaAccount') -Destination (Join-Path -Path $script:stepsPath -ChildPath 'GmsaAccount') -Recurse

            $steps = @(Get-SqlInstallStep -Path $script:stepsPath -Topology Standalone -CustomStep @{ GmsaAccount = @{ Mode = 'Execute' } } -ExecutionMode @{ ad = 'Handoff'; SQL = 'Verify' })

            ($steps | Where-Object -FilterScript { $_.Name -eq 'GmsaAccount' }).Mode | Should -BeExactly 'Handoff'
            ($steps | Where-Object -FilterScript { $_.Name -eq 'GmsaAccount' }).OwnerTeam | Should -BeExactly 'AD'
            ($steps | Where-Object -FilterScript { $_.Name -eq 'ErrorLog' }).Mode | Should -BeExactly 'Execute'
        }

        It 'Refuses a team mode that a step of the team does not offer' {
            $folder = Join-Path -Path $script:stepsPath -ChildPath 'GmsaAccount'
            Copy-Item -LiteralPath (Join-Path -Path $script:packagePath -ChildPath 'Steps\GmsaAccount') -Destination $folder -Recurse
            $manifest = Join-Path -Path $folder -ChildPath 'step.psd1'
            (Get-Content -LiteralPath $manifest -Raw).Replace("@('Execute', 'Verify', 'Handoff')", "@('Execute')") | Set-Content -LiteralPath $manifest

            { Get-SqlInstallStep -Path $script:stepsPath -Topology Standalone -ExecutionMode @{ AD = 'Handoff' } } | Should -Throw "*The profiles set the team AD to Handoff, and the step 'GmsaAccount' offers only Execute*"
        }

        It 'Leaves out steps for other topologies' {
            (Get-Content -LiteralPath $script:manifestPath -Raw).Replace("@('Standalone')", "@('AG')") | Set-Content -LiteralPath $script:manifestPath

            Get-SqlInstallStep -Path $script:stepsPath -Topology Standalone | Should -BeNullOrEmpty
        }
    }

    Context 'Select-SqlInstallModuleVersion' {
        It 'Picks <Expected> for <Name>' -ForEach @(
            @{ Name = 'a minimum version'; Specification = @{ MinimumVersion = '2.9.3' }; Expected = '2.10.1' }
            @{ Name = 'an exact version'; Specification = @{ RequiredVersion = '2.9.3' }; Expected = '2.9.3' }
            @{ Name = 'a minimum nothing installed meets'; Specification = @{ MinimumVersion = '3.0.0' }; Expected = $null }
            @{ Name = 'an exact version that is missing'; Specification = @{ RequiredVersion = '2.9.4' }; Expected = $null }
        ) {
            InModuleScope -ModuleName 'SqlInstall' -Parameters @{ Specification = $Specification; Expected = $Expected } -ScriptBlock {
                param ($Specification, $Expected)
                $installed = @('2.8.0', '2.9.3', '2.10.1') | ForEach-Object -Process { [pscustomobject]@{ Version = [version]$_ } }

                $selected = Select-SqlInstallModuleVersion -Specification $Specification -Module $installed

                if ($Expected) {
                    $selected.Version | Should -Be ([version]$Expected)
                }
                else {
                    $selected | Should -BeNullOrEmpty
                }
            }
        }
    }
    Context 'Resolve-SqlInstallSecret' {
        It 'Uses empty passwords for gMSA accounts without reading secrets' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Get-Secret -MockWith { throw 'not expected' }
                $settings = @{ edition = 'Developer'; authenticationMode = 'Windows'; engineAccount = @{ type = 'Gmsa'; name = 'CONTOSO\sql01$' }; agentAccount = @{ type = 'Virtual' } }

                $secrets = Resolve-SqlInstallSecret -Settings $settings -Cache @{}

                $secrets.Engine.UserName | Should -BeExactly 'CONTOSO\sql01$'
                $secrets.Engine.Password.Length | Should -Be 0
                $secrets.Agent | Should -BeNullOrEmpty
                $secrets.Sa | Should -BeNullOrEmpty
                Should -Invoke -CommandName Get-Secret -Times 0 -Exactly
            }
        }

        It 'Reads each referenced secret once and accepts PSCredential secrets' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Get-Secret -ParameterFilter { $Name -eq 'SqlSvc' } -MockWith { [System.Net.NetworkCredential]::new('', 'svc-value').SecurePassword }
                Mock -CommandName Get-Secret -ParameterFilter { $Name -eq 'SqlSa' } -MockWith { [pscredential]::new('ignored', [System.Net.NetworkCredential]::new('', 'sa-value').SecurePassword) }
                $settings = @{
                    edition            = 'Standard'
                    authenticationMode = 'Mixed'
                    saSecretName       = 'SqlSa'
                    engineAccount      = @{ type = 'DomainUser'; name = 'CONTOSO\svc-sql'; secretName = 'SqlSvc' }
                    agentAccount       = @{ type = 'DomainUser'; name = 'CONTOSO\svc-sql'; secretName = 'SqlSvc' }
                }
                $cache = @{}

                $secrets = Resolve-SqlInstallSecret -Settings $settings -Cache $cache

                $secrets.Engine.GetNetworkCredential().Password | Should -BeExactly 'svc-value'
                $secrets.Agent.UserName | Should -BeExactly 'CONTOSO\svc-sql'
                $secrets.Sa.UserName | Should -BeExactly 'sa'
                $secrets.Sa.GetNetworkCredential().Password | Should -BeExactly 'sa-value'
                $cache.Keys | Sort-Object | Should -Be @('SqlSa', 'SqlSvc')
                Should -Invoke -CommandName Get-Secret -ParameterFilter { $Name -eq 'SqlSvc' } -Times 1 -Exactly
            }
        }

        It 'Gives Express no agent account' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                $settings = @{ edition = 'Express'; authenticationMode = 'Windows'; engineAccount = @{ type = 'Virtual' }; agentAccount = @{ type = 'Gmsa'; name = 'CONTOSO\x$' } }

                (Resolve-SqlInstallSecret -Settings $settings -Cache @{}).Agent | Should -BeNullOrEmpty
            }
        }

        It 'Refuses a secret stored as plain text' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Get-Secret -MockWith { 'plain' }
                $settings = @{ edition = 'Developer'; authenticationMode = 'Mixed'; saSecretName = 'SqlSa'; engineAccount = @{ type = 'Virtual' } }

                { Resolve-SqlInstallSecret -Settings $settings -Cache @{} } | Should -Throw '*SecureString or a PSCredential*'
            }
        }
    }

    Context 'Find-SqlInstallLogSecret' {
        It 'Finds a resolved secret value and secret patterns without returning them' {
            $logs = Join-Path -Path $TestDrive -ChildPath 'scan-logs'
            $null = New-Item -Path $logs -ItemType Directory
            Set-Content -LiteralPath (Join-Path -Path $logs -ChildPath 'SQLN1.jsonl') -Value '{"Message":"login with Tr0ub4dor&3 failed"}'
            Set-Content -LiteralPath (Join-Path -Path $logs -ChildPath 'transcript.txt') -Value 'Server=sql1;Password=Sup3rSecret!;'
            Set-Content -LiteralPath (Join-Path -Path $logs -ChildPath 'clean.txt') -Value 'Step Spn: NoChange'

            $findings = @(Find-SqlInstallLogSecret -Path $logs -SecretValue @('Tr0ub4dor&3'))

            $findings.Count | Should -Be 2
            ($findings | Where-Object -FilterScript { $_.File -eq 'SQLN1.jsonl' }).Rule | Should -Be 'ResolvedSecret'
            ($findings | Where-Object -FilterScript { $_.File -eq 'transcript.txt' }).Rule | Should -Be 'ConnectionStringPassword'
            ($findings | Out-String) | Should -Not -Match 'Tr0ub4dor'
        }
    }

    Context 'Invoke-SqlInstallNode' {
        BeforeAll {
            $script:nodeData = @{
                ComputerName = 'SQLN1'
                Settings     = @{ instanceName = 'MSSQLSERVER'; tcpPort = 1433; edition = 'Developer' }
                Origin       = @{}
                Facts        = @{}
            }
            $script:testPackage = [pscustomobject]@{
                ContentHash = 'ABC'
                Definition  = @{ SqlVersion = '2022'; Topology = 'Standalone' }
                Steps       = @(
                    [pscustomobject]@{ Name = 'PowerPlan'; Phase = 'PreInstall'; RequiresReboot = $false }
                    [pscustomobject]@{ Name = 'ErrorLog'; Phase = 'PostInstall'; RequiresReboot = $false }
                    [pscustomobject]@{ Name = 'ServiceRestart'; Phase = 'PostInstall'; RequiresReboot = $false }
                )
            }
        }

        BeforeEach {
            $script:runRoot = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
            $script:nodeParameters = @{ Package = $script:testPackage; Node = $script:nodeData; Secrets = [pscustomobject]@{}; RunRoot = $script:runRoot }
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Open-SqlInstallSession -MockWith { 'session' }
                Mock -CommandName Remove-PSSession -RemoveParameterType Session -MockWith { }
                Mock -CommandName Restart-Computer -MockWith { }
                Mock -CommandName Wait-SqlInstallInstanceService -MockWith { }
                Mock -CommandName Test-SqlStepPowerPlan -MockWith { $true }
                Mock -CommandName Set-SqlStepPowerPlan -MockWith { @{} }
                Mock -CommandName Test-SqlStepErrorLogApplicable -MockWith { $true }
                Mock -CommandName Test-SqlStepErrorLog -MockWith { $true }
                Mock -CommandName Set-SqlStepErrorLog -MockWith { @{} }
                Mock -CommandName Restart-DbaService -MockWith { }
            }
        }

        It 'Reports no change when every step is in its desired state' {
            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters $script:nodeParameters -ScriptBlock {
                param ($Package, $Node, $Secrets, $RunRoot)
                Invoke-SqlInstallNode -Package $Package -Node $Node -Secrets $Secrets -RunRoot $RunRoot
            }

            $result.Status | Should -Be 'Succeeded'
            $result.Changed | Should -Be 0
            $result.Steps.Status | Should -Be @('NoChange', 'NoChange', 'NoChange')
            (Get-Content -LiteralPath (Join-Path -Path $script:runRoot -ChildPath 'state\SQLN1.json') -Raw | ConvertFrom-Json).Status | Should -Be 'Completed'
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Should -Invoke -CommandName Set-SqlStepPowerPlan -Times 0 -Exactly
                Should -Invoke -CommandName Restart-DbaService -Times 0 -Exactly
            }
        }

        It 'Runs Set only when Test fails and tests again afterwards' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                $script:powerPlanSet = $false
                Mock -CommandName Test-SqlStepPowerPlan -MockWith { $script:powerPlanSet }
                Mock -CommandName Set-SqlStepPowerPlan -MockWith { $script:powerPlanSet = $true; @{ Message = 'done' } }
                Mock -CommandName Write-PSFMessage -MockWith { }
            }

            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters $script:nodeParameters -ScriptBlock {
                param ($Package, $Node, $Secrets, $RunRoot)
                Invoke-SqlInstallNode -Package $Package -Node $Node -Secrets $Secrets -RunRoot $RunRoot
            }

            $result.Changed | Should -Be 1
            $result.Steps[0].Status | Should -Be 'Changed'
            $result.Steps[0].Message | Should -Be 'done'
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Should -Invoke -CommandName Set-SqlStepPowerPlan -Times 1 -Exactly
                Should -Invoke -CommandName Test-SqlStepPowerPlan -Times 2 -Exactly
                Should -Invoke -CommandName Write-PSFMessage -Times 3 -Exactly -ParameterFilter { $Data.Event -eq 'Step' -and 'SQLN1' -in $Tag }
                Should -Invoke -CommandName Write-PSFMessage -Times 1 -Exactly -ParameterFilter { $Data.Event -eq 'Step' -and $Data.Step -eq 'PowerPlan' -and $Data.Status -eq 'Changed' }
            }
        }

        It 'Changes nothing and writes no checkpoint with -WhatIf' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Test-SqlStepPowerPlan -MockWith { $false }
            }

            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters $script:nodeParameters -ScriptBlock {
                param ($Package, $Node, $Secrets, $RunRoot)
                Invoke-SqlInstallNode -Package $Package -Node $Node -Secrets $Secrets -RunRoot $RunRoot -WhatIf
            }

            $result.Steps[0].Status | Should -Be 'WouldChange'
            $result.Changed | Should -Be 1
            Test-Path -LiteralPath (Join-Path -Path $script:runRoot -ChildPath 'state\SQLN1.json') | Should -BeFalse
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Should -Invoke -CommandName Set-SqlStepPowerPlan -Times 0 -Exactly
            }
        }

        It 'Restarts the node and reopens the session when a step needs it' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                $script:powerPlanSet = $false
                Mock -CommandName Test-SqlStepPowerPlan -MockWith { $script:powerPlanSet }
                Mock -CommandName Set-SqlStepPowerPlan -MockWith { $script:powerPlanSet = $true; @{ RebootRequired = $true } }
            }

            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters $script:nodeParameters -ScriptBlock {
                param ($Package, $Node, $Secrets, $RunRoot)
                Invoke-SqlInstallNode -Package $Package -Node $Node -Secrets $Secrets -RunRoot $RunRoot
            }

            $result.Status | Should -Be 'Succeeded'
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Should -Invoke -CommandName Restart-Computer -Times 1 -Exactly -ParameterFilter { $ComputerName -eq 'SQLN1' -and $Wait -and $For -eq 'WinRM' }
                Should -Invoke -CommandName Open-SqlInstallSession -Times 2 -Exactly
                Should -Invoke -CommandName Wait-SqlInstallInstanceService -Times 1 -Exactly -ParameterFilter { $TimeoutSeconds -eq 1800 }
            }
        }

        It 'Stops at a failed step and tests every step again in the next run' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Test-SqlStepErrorLog -MockWith { $false }
                Mock -CommandName Set-SqlStepErrorLog -MockWith { throw 'access denied' }
            }

            $first = InModuleScope -ModuleName 'SqlInstall' -Parameters $script:nodeParameters -ScriptBlock {
                param ($Package, $Node, $Secrets, $RunRoot)
                Invoke-SqlInstallNode -Package $Package -Node $Node -Secrets $Secrets -RunRoot $RunRoot
            }

            $first.Status | Should -Be 'Failed'
            $first.Error | Should -Match 'ErrorLog failed: access denied'
            $first.Steps.Step | Should -Be @('PowerPlan', 'ErrorLog')
            $checkpoint = Get-Content -LiteralPath (Join-Path -Path $script:runRoot -ChildPath 'state\SQLN1.json') -Raw | ConvertFrom-Json
            $checkpoint.Status | Should -Be 'Failed'
            $checkpoint.CompletedSteps | Should -Be @('PowerPlan')

            # The node was restored in between: the power plan differs again and must be set again.
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                $script:powerPlanSet = $false
                Mock -CommandName Test-SqlStepPowerPlan -MockWith { $script:powerPlanSet }
                Mock -CommandName Set-SqlStepPowerPlan -MockWith { $script:powerPlanSet = $true; @{} }
                Mock -CommandName Test-SqlStepErrorLog -MockWith { $true }
            }
            $second = InModuleScope -ModuleName 'SqlInstall' -Parameters $script:nodeParameters -ScriptBlock {
                param ($Package, $Node, $Secrets, $RunRoot)
                Invoke-SqlInstallNode -Package $Package -Node $Node -Secrets $Secrets -RunRoot $RunRoot
            }

            $second.Status | Should -Be 'Succeeded'
            $second.Steps.Status | Should -Be @('Changed', 'NoChange', 'NoChange')
        }

        It 'Resumes after the completed steps when the last run stopped without a result' {
            $statePath = Join-Path -Path $script:runRoot -ChildPath 'state\SQLN1.json'
            $null = New-Item -Path (Split-Path -Path $statePath -Parent) -ItemType Directory -Force
            @{ ContentHash = $script:nodeParameters.Package.ContentHash; Status = 'InProgress'; CompletedSteps = @('PowerPlan'); RestartSqlService = $false } |
                ConvertTo-Json | Set-Content -LiteralPath $statePath
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Test-SqlStepPowerPlan -MockWith { throw 'must not be tested again' }
            }

            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters $script:nodeParameters -ScriptBlock {
                param ($Package, $Node, $Secrets, $RunRoot)
                Invoke-SqlInstallNode -Package $Package -Node $Node -Secrets $Secrets -RunRoot $RunRoot
            }

            $result.Status | Should -Be 'Succeeded'
            $result.Steps.Status | Should -Be @('Resumed', 'NoChange', 'NoChange')
        }

        It 'Keeps a pending service restart from a failed run' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                $statePath = Join-Path -Path $TestDrive -ChildPath 'failed.json'
                Set-Content -LiteralPath $statePath -Value (@{ ContentHash = 'abc'; Status = 'Failed'; CompletedSteps = @('Network'); RestartSqlService = $true } | ConvertTo-Json)

                $state = Get-SqlInstallCheckpoint -Path $statePath -ContentHash 'abc'
                $state.Resumed | Should -BeFalse
                $state.CompletedSteps.Count | Should -Be 0
                $state.RestartSqlService | Should -BeTrue

                (Get-SqlInstallCheckpoint -Path $statePath -ContentHash 'other').RestartSqlService | Should -BeFalse
            }
        }

        It 'Fails a step whose test still finds a difference after Set' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Test-SqlStepPowerPlan -MockWith { $false }
            }

            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters $script:nodeParameters -ScriptBlock {
                param ($Package, $Node, $Secrets, $RunRoot)
                Invoke-SqlInstallNode -Package $Package -Node $Node -Secrets $Secrets -RunRoot $RunRoot
            }

            $result.Status | Should -Be 'Failed'
            $result.Steps[0].Message | Should -Match 'still finds a difference'
        }

        It 'Restarts the SQL Server services when a step asks for it' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                $script:errorLogSet = $false
                Mock -CommandName Test-SqlStepErrorLog -MockWith { $script:errorLogSet }
                Mock -CommandName Set-SqlStepErrorLog -MockWith { $script:errorLogSet = $true; @{ RestartSqlService = $true } }
            }

            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters $script:nodeParameters -ScriptBlock {
                param ($Package, $Node, $Secrets, $RunRoot)
                Invoke-SqlInstallNode -Package $Package -Node $Node -Secrets $Secrets -RunRoot $RunRoot
            }

            $result.Steps.Status | Should -Be @('NoChange', 'Changed', 'Changed')
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Should -Invoke -CommandName Restart-DbaService -Times 1 -Exactly -ParameterFilter { $SqlInstance -eq 'SQLN1' -and ($Type -join ',') -eq 'Engine,Agent' }
            }
        }

        It 'Skips a step that does not apply' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Test-SqlStepErrorLogApplicable -MockWith { $false }
            }

            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters $script:nodeParameters -ScriptBlock {
                param ($Package, $Node, $Secrets, $RunRoot)
                Invoke-SqlInstallNode -Package $Package -Node $Node -Secrets $Secrets -RunRoot $RunRoot
            }

            $result.Steps[1].Status | Should -Be 'NotApplicable'
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Should -Invoke -CommandName Test-SqlStepErrorLog -Times 0 -Exactly
            }
        }

        It 'Carries a step''s report on every status without counting it as a change' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Test-SqlStepErrorLogApplicable -MockWith { $false }
                function script:Get-SqlStepPowerPlanReport { param ($Context) @{ Text = 'SSMS 21.6.17, out of support.'; Attention = $true } }
                function script:Get-SqlStepErrorLogReport { param ($Context) throw 'The registry is not readable.' }
            }
            try {
                $result = InModuleScope -ModuleName 'SqlInstall' -Parameters $script:nodeParameters -ScriptBlock {
                    param ($Package, $Node, $Secrets, $RunRoot)
                    Invoke-SqlInstallNode -Package $Package -Node $Node -Secrets $Secrets -RunRoot $RunRoot
                }
            }
            finally {
                InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                    Remove-Item -Path 'function:Get-SqlStepPowerPlanReport', 'function:Get-SqlStepErrorLogReport' -ErrorAction SilentlyContinue
                }
            }

            $result.Status | Should -Be 'Succeeded'
            $result.Changed | Should -Be 0
            $result.Steps[0].Status | Should -Be 'NoChange'
            $result.Steps[0].Report | Should -Be 'SSMS 21.6.17, out of support.'
            $result.Steps[0].Attention | Should -BeTrue
            $result.Steps[1].Status | Should -Be 'NotApplicable'
            $result.Steps[1].Report | Should -BeLike 'The step could not report: The registry is not readable.'
            $result.Steps[2].Report | Should -BeNullOrEmpty
            $result.Steps[2].Attention | Should -BeFalse
        }

        It 'Runs only the test of a step in the mode Verify and fails a missing state' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Test-SqlStepPowerPlan -MockWith { $false }
                Mock -CommandName Write-PSFMessage -MockWith { }
            }
            $package = [pscustomobject]@{ ContentHash = 'ABC'; Definition = @{ SqlVersion = '2022'; Topology = 'Standalone' }; Steps = @([pscustomobject]@{ Name = 'PowerPlan'; Phase = 'PreInstall'; RequiresReboot = $false; Mode = 'Verify'; OwnerTeam = 'Windows' }) }

            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters ($script:nodeParameters + @{ TestPackage = $package }) -ScriptBlock {
                param ($Package, $Node, $Secrets, $RunRoot, $TestPackage)
                Invoke-SqlInstallNode -Package $TestPackage -Node $Node -Secrets $Secrets -RunRoot $RunRoot
            }

            $result.Status | Should -Be 'Failed'
            $result.Steps[0].Message | Should -BeLike '*mode Verify and finds the state missing: the Windows team provides it*'
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Should -Invoke -CommandName Set-SqlStepPowerPlan -Times 0 -Exactly
            }
        }

        It 'Fails a missing state in the mode Handoff with the filled request for the owner team' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Test-SqlStepPowerPlan -MockWith { $false }
                Mock -CommandName Write-PSFMessage -MockWith { }
            }
            $step = [pscustomobject]@{ Name = 'PowerPlan'; Phase = 'PreInstall'; RequiresReboot = $false; Mode = 'Handoff'; OwnerTeam = 'AD'; Parameters = @{ Paths = @('S:\Data', 'L:\Log') }; RequestTemplate = 'Exclude {Paths} on {ComputerName}, port {tcpPort}, {Unknown}.' }
            $package = [pscustomobject]@{ ContentHash = 'ABC'; Definition = @{ SqlVersion = '2022'; Topology = 'Standalone' }; Steps = @($step) }

            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters ($script:nodeParameters + @{ TestPackage = $package }) -ScriptBlock {
                param ($Package, $Node, $Secrets, $RunRoot, $TestPackage)
                Invoke-SqlInstallNode -Package $TestPackage -Node $Node -Secrets $Secrets -RunRoot $RunRoot
            }

            $result.Steps[0].Status | Should -Be 'Failed'
            $result.Steps[0].Message | Should -BeExactly 'Waiting for the AD team: Exclude S:\Data, L:\Log on SQLN1, port 1433, {Unknown}. The request is in prerequisites/requests.md. Run the package again when it is done.'
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Should -Invoke -CommandName Set-SqlStepPowerPlan -Times 0 -Exactly
            }
        }

        It 'Names Handoff as the way out when <Team> step in Execute meets access denied' -ForEach @(
            @{ Team = 'an AD'; OwnerTeam = 'AD'; Remedy = $true }
            @{ Team = 'a SQL'; OwnerTeam = 'SQL'; Remedy = $false }
        ) {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Test-SqlStepPowerPlan -MockWith { $false }
                Mock -CommandName Set-SqlStepPowerPlan -MockWith { throw [System.UnauthorizedAccessException]::new('Access is denied.') }
                Mock -CommandName Write-PSFMessage -MockWith { }
            }
            $step = [pscustomobject]@{ Name = 'PowerPlan'; Phase = 'PreInstall'; RequiresReboot = $false; Mode = 'Execute'; OwnerTeam = $OwnerTeam; Parameters = @{} }
            $package = [pscustomobject]@{ ContentHash = 'ABC'; Definition = @{ SqlVersion = '2022'; Topology = 'Standalone' }; Steps = @($step) }

            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters ($script:nodeParameters + @{ TestPackage = $package }) -ScriptBlock {
                param ($Package, $Node, $Secrets, $RunRoot, $TestPackage)
                Invoke-SqlInstallNode -Package $TestPackage -Node $Node -Secrets $Secrets -RunRoot $RunRoot
            }

            $result.Steps[0].Status | Should -Be 'Failed'
            if ($Remedy) {
                $result.Steps[0].Message | Should -BeExactly 'Access is denied. The run identity lacks the rights of the AD team for this step: have them delegated to it, or set the team AD to Handoff in the profile, so the package carries a request and a script for that team.'
            }
            else {
                $result.Steps[0].Message | Should -BeExactly 'Access is denied.'
            }
        }

        It 'Gives the step its values in Context.Parameters' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Test-SqlStepPowerPlan -MockWith { $Context.Parameters['Text'] -ceq 'hi' }
            }
            $package = [pscustomobject]@{ ContentHash = 'ABC'; Definition = @{ SqlVersion = '2022'; Topology = 'Standalone' }; Steps = @([pscustomobject]@{ Name = 'PowerPlan'; Phase = 'PreInstall'; RequiresReboot = $false; Mode = 'Execute'; Parameters = @{ Text = 'hi' } }) }

            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters ($script:nodeParameters + @{ TestPackage = $package }) -ScriptBlock {
                param ($Package, $Node, $Secrets, $RunRoot, $TestPackage)
                Invoke-SqlInstallNode -Package $TestPackage -Node $Node -Secrets $Secrets -RunRoot $RunRoot
            }

            $result.Steps[0].Status | Should -Be 'NoChange'
        }

        It 'Runs a FirstNode step only on the first node' {
            $package = [pscustomobject]@{
                ContentHash = 'ABC'
                Definition  = @{ SqlVersion = '2022'; Topology = 'FCI' }
                Nodes       = @(@{ ComputerName = 'SQLN1'; NodeOrder = 2 }, @{ ComputerName = 'SQLN0'; NodeOrder = 1 })
                Steps       = @([pscustomobject]@{ Name = 'PowerPlan'; Phase = 'PreInstall'; RequiresReboot = $false; Scope = 'FirstNode' })
            }

            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters ($script:nodeParameters + @{ TestPackage = $package }) -ScriptBlock {
                param ($Package, $Node, $Secrets, $RunRoot, $TestPackage)
                Invoke-SqlInstallNode -Package $TestPackage -Node $Node -Secrets $Secrets -RunRoot $RunRoot
            }

            $result.Steps[0].Status | Should -Be 'NotApplicable'
            $result.Steps[0].Message | Should -Be 'Runs once, on the first node SQLN0.'
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Should -Invoke -CommandName Test-SqlStepPowerPlan -Times 0 -Exactly
            }
        }

        It 'Reports a node it cannot reach as failed without throwing' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Open-SqlInstallSession -MockWith { throw 'WinRM cannot complete the operation.' }
            }

            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters $script:nodeParameters -ScriptBlock {
                param ($Package, $Node, $Secrets, $RunRoot)
                Invoke-SqlInstallNode -Package $Package -Node $Node -Secrets $Secrets -RunRoot $RunRoot
            }

            $result.Status | Should -Be 'Failed'
            $result.Error | Should -Match 'WinRM'
        }
    }

    Context 'Test-SqlInstallAccessDenied' {
        It 'Recognizes <Name>' -ForEach @(
            @{ Name = 'an UnauthorizedAccessException'; Exception = { [System.UnauthorizedAccessException]::new('Nope.') }; Expected = $true }
            @{ Name = 'the HRESULT 0x80070005 in an inner exception'; Exception = { [System.InvalidOperationException]::new('Outer', [System.ComponentModel.Win32Exception]::new(5)) }; Expected = $true }
            @{ Name = 'the LDAP result insufficient access rights'; Exception = { [System.Exception]::new('00002098: SecErr: DSID-03150F94, problem 4003 (INSUFF_ACCESS_RIGHTS), data 0') }; Expected = $true }
            @{ Name = 'another error as no access problem'; Exception = { [System.Exception]::new('The server is not operational.') }; Expected = $false }
        ) {
            $record = [System.Management.Automation.ErrorRecord]::new((& $Exception), 'Test', 'NotSpecified', $null)
            InModuleScope -ModuleName 'SqlInstall' -Parameters @{ Record = $record; Expected = $Expected } -ScriptBlock {
                param ($Record, $Expected)
                Test-SqlInstallAccessDenied -ErrorRecord $Record | Should -Be $Expected
            }
        }
    }

    Context 'ConvertTo-SqlInstallLdapValue' {
        It 'Escapes the LDAP filter characters of a value' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                ConvertTo-SqlInstallLdapValue -Value 'a*b(c)d\e' | Should -BeExactly 'a\2ab\28c\29d\5ce'
            }
        }
    }

    Context 'Invoke-SqlInstallPrerequisite' {
        BeforeAll {
            $script:stagePackage = {
                param ([object[]]$Step)
                [pscustomobject]@{
                    ContentHash = 'ABC'
                    Definition  = @{ SqlVersion = '2022'; Topology = 'Standalone' }
                    Nodes       = @(@{ ComputerName = 'SQLN1'; NodeOrder = 1; Settings = @{} }, @{ ComputerName = 'SQLN2'; NodeOrder = 2; Settings = @{} })
                    Steps       = $Step
                }
            }
            $script:stageNodes = [System.Collections.IDictionary[]]@(
                @{ ComputerName = 'SQLN1'; Settings = @{ instanceName = 'MSSQLSERVER'; tcpPort = 1433 }; Origin = @{}; Facts = @{} }
                @{ ComputerName = 'SQLN2'; Settings = @{ instanceName = 'MSSQLSERVER'; tcpPort = 1433 }; Origin = @{}; Facts = @{} }
            )
        }

        BeforeEach {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Open-SqlInstallSession -MockWith { 'session' }
                Mock -CommandName Remove-PSSession -RemoveParameterType Session -MockWith { }
                Mock -CommandName Write-PSFMessage -MockWith { }
                function script:Test-SqlStepStageOne { param ($Context) $Context.ComputerName -ceq 'SQLN1' }
                function script:Set-SqlStepStageOne { throw 'must not change anything' }
                function script:Get-SqlStepStageOneRequest { param ($Context) "Create the thing for $($Context.ComputerName)." }
                function script:Test-SqlStepStageOnce { throw 'The directory is not reachable.' }
                function script:Set-SqlStepStageOnce { throw 'must not change anything' }
            }
        }

        AfterEach {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Remove-Item -Path 'function:Test-SqlStepStageOne', 'function:Set-SqlStepStageOne', 'function:Get-SqlStepStageOneRequest', 'function:Test-SqlStepStageOnce', 'function:Set-SqlStepStageOnce' -ErrorAction SilentlyContinue
            }
        }

        It 'Tests Verify and Handoff steps of PreInstall and Validate on each node without changing anything' {
            $package = & $script:stagePackage @(
                [pscustomobject]@{ Name = 'StageOne'; Phase = 'PreInstall'; Scope = 'EveryNode'; Mode = 'Handoff'; OwnerTeam = 'AD'; Parameters = @{} }
                [pscustomobject]@{ Name = 'StageOnce'; Phase = 'Validate'; Scope = 'FirstNode'; Mode = 'Verify'; OwnerTeam = 'Network'; Parameters = @{} }
                [pscustomobject]@{ Name = 'StageLater'; Phase = 'PostInstall'; Scope = 'EveryNode'; Mode = 'Verify'; OwnerTeam = 'AD'; Parameters = @{} }
                [pscustomobject]@{ Name = 'StageSql'; Phase = 'PreInstall'; Scope = 'EveryNode'; Mode = 'Execute'; OwnerTeam = 'SQL'; Parameters = @{} }
            )

            $results = @(InModuleScope -ModuleName 'SqlInstall' -Parameters @{ Package = $package; Nodes = $script:stageNodes } -ScriptBlock {
                    param ($Package, $Nodes)
                    Invoke-SqlInstallPrerequisite -Package $Package -Node $Nodes -SecretsByNode @{ SQLN1 = [pscustomobject]@{}; SQLN2 = [pscustomobject]@{} }
                })

            $results.Count | Should -Be 3
            $results[0].ComputerName | Should -BeExactly 'SQLN1'
            $results[0].Step | Should -BeExactly 'StageOne'
            $results[0].Status | Should -BeExactly 'Fulfilled'
            $results[1].Step | Should -BeExactly 'StageOnce'
            $results[1].Status | Should -BeExactly 'Error'
            $results[1].Message | Should -BeLike '*The directory is not reachable.*'
            $results[2].ComputerName | Should -BeExactly 'SQLN2'
            $results[2].Status | Should -BeExactly 'Open'
            $results[2].Message | Should -BeExactly 'Waiting for the AD team: Create the thing for SQLN2.'
        }

        It 'Reports a node it cannot reach as an error and never throws' {
            $package = & $script:stagePackage @([pscustomobject]@{ Name = 'StageOne'; Phase = 'PreInstall'; Scope = 'EveryNode'; Mode = 'Verify'; OwnerTeam = 'AD'; Parameters = @{} })

            $results = @(InModuleScope -ModuleName 'SqlInstall' -Parameters @{ Package = $package; Nodes = $script:stageNodes } -ScriptBlock {
                    param ($Package, $Nodes)
                    Mock -CommandName Open-SqlInstallSession -MockWith { throw 'WinRM cannot complete the operation.' }
                    Invoke-SqlInstallPrerequisite -Package $Package -Node $Nodes -SecretsByNode @{}
                })

            $results.Count | Should -Be 2
            @($results.Status | Select-Object -Unique) | Should -Be @('Error')
            $results[0].Message | Should -BeLike 'The node could not be checked: WinRM cannot complete the operation.*'
        }

        It 'Returns nothing and opens no session without a Verify or Handoff step' {
            $package = & $script:stagePackage @([pscustomobject]@{ Name = 'StageOne'; Phase = 'PreInstall'; Scope = 'EveryNode'; Mode = 'Execute'; OwnerTeam = 'AD'; Parameters = @{} })

            InModuleScope -ModuleName 'SqlInstall' -Parameters @{ Package = $package; Nodes = $script:stageNodes } -ScriptBlock {
                param ($Package, $Nodes)
                Invoke-SqlInstallPrerequisite -Package $Package -Node $Nodes -SecretsByNode @{} | Should -BeNullOrEmpty
                Should -Invoke -CommandName Open-SqlInstallSession -Times 0 -Exactly
            }
        }
    }

    Context 'Wait-SqlInstallInstanceService' {
        It 'Waits for the services of <Instance>' -ForEach @(
            @{ Instance = 'MSSQLSERVER'; Names = @('MSSQLSERVER', 'SQLSERVERAGENT') }
            @{ Instance = 'SALES'; Names = @('MSSQL$SALES', 'SQLAgent$SALES') }
        ) {
            InModuleScope -ModuleName 'SqlInstall' -Parameters @{ Instance = $Instance; Names = $Names } -ScriptBlock {
                param ($Instance, $Names)
                Mock -CommandName Invoke-Command -RemoveParameterType Session -MockWith { }
                $context = [pscustomobject]@{ ComputerName = 'SQLN1'; Session = 'session'; Settings = @{ instanceName = $Instance } }

                Wait-SqlInstallInstanceService -Context $context -TimeoutSeconds 60

                # Each name separately: a list wrapped once more reaches the node as one joined name, which no service has.
                Should -Invoke -CommandName Invoke-Command -Times 1 -Exactly -ParameterFilter {
                    @($ArgumentList[0]).Count -eq 2 -and $ArgumentList[0][0] -eq $Names[0] -and $ArgumentList[0][1] -eq $Names[1] -and $ArgumentList[1] -eq 60
                }
            }
        }

        It 'Names the services that did not run within the timeout' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Invoke-Command -RemoveParameterType Session -MockWith { 'SQLSERVERAGENT' }
                $context = [pscustomobject]@{ ComputerName = 'SQLN1'; Session = 'session'; Settings = @{ instanceName = 'MSSQLSERVER' } }

                { Wait-SqlInstallInstanceService -Context $context -TimeoutSeconds 60 } | Should -Throw 'After the restart, SQLSERVERAGENT did not run on SQLN1 within 60 seconds.'
            }
        }
    }

    Context 'Get-SqlInstallResultKey and ConvertTo-SqlInstallCheckResult' {
        It 'Reads the key ID and the key from the secret PSU showed' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                $keyText = [System.Convert]::ToBase64String([byte[]](1..32))
                Mock -CommandName Get-Secret -ParameterFilter { $Name -eq 'SqlWizardResultKey' } -MockWith { "k-7c2e91:$keyText" }

                $key = Get-SqlInstallResultKey

                $key.KeyId | Should -BeExactly 'k-7C2E91'
                $key.Key.Count | Should -Be 32
            }
        }

        It 'Takes a value without key ID as the key alone' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Get-Secret -MockWith { [System.Convert]::ToBase64String([byte[]](1..32)) }

                (Get-SqlInstallResultKey).KeyId | Should -BeExactly ''
            }
        }

        It 'Returns nothing when the vault has no key, and refuses a value that is no key' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Get-Secret -MockWith { throw 'Secret not found.' }
                Get-SqlInstallResultKey -WarningAction SilentlyContinue | Should -BeNullOrEmpty

                Mock -CommandName Get-Secret -MockWith { 'k-7C2E91:short' }
                { Get-SqlInstallResultKey } | Should -Throw '*holds no signing key of PSU*'
            }
        }

        It 'Signs the exact text of the body and names each request with its outcome' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                $keyBytes = [byte[]](1..32)
                $package = [pscustomobject]@{ Definition = @{ DefinitionName = 'WP16'; Version = 2 }; ContentHash = 'ABC123' }
                $rows = @(
                    [pscustomobject]@{ ComputerName = 'N1'; Step = 'GmsaAccount'; OwnerTeam = 'AD'; Mode = 'Handoff'; Status = 'Fulfilled'; Message = 'gMSA exists' }
                    [pscustomobject]@{ ComputerName = 'N2'; Step = 'GmsaAccount'; OwnerTeam = 'AD'; Mode = 'Handoff'; Status = 'Open'; Message = 'N2$ may not retrieve' }
                    [pscustomobject]@{ ComputerName = 'N1'; Step = 'Spn'; OwnerTeam = 'ad'; Mode = 'Handoff'; Status = 'Fulfilled'; Message = $null }
                    [pscustomobject]@{ ComputerName = 'N1'; Step = 'Dns'; OwnerTeam = 'Network'; Mode = 'Handoff'; Status = 'Error'; Message = 'no access' }
                )
                $requests = @(
                    [pscustomobject]@{ requestKey = 'k1'; team = 'AD'; step = 'GmsaAccount'; title = 'Create the gMSA' }
                    [pscustomobject]@{ requestKey = 'k2'; team = 'AD'; step = 'Spn'; title = 'Register the SPNs' }
                    [pscustomobject]@{ requestKey = 'k3'; team = 'Network'; step = 'Dns'; title = 'DNS record' }
                    [pscustomobject]@{ requestKey = 'k4'; team = 'Network'; step = 'Firewall'; title = 'Open the port' }
                )

                $result = ConvertTo-SqlInstallCheckResult -Package $package -Prerequisite $rows -Request $requests -ResultKey ([pscustomobject]@{ KeyId = 'k-7C2E91'; Key = $keyBytes })

                $result.Signed | Should -BeTrue
                $result.Status | Should -BeExactly 'Error'
                $document = [System.Text.Json.JsonDocument]::Parse($result.Text)
                try {
                    $bodyText = $document.RootElement.GetProperty('body').GetRawText()
                    $signature = $document.RootElement.GetProperty('signature').GetString()
                    $document.RootElement.GetProperty('format').GetString() | Should -BeExactly 'SqlWizardCheckResult/1'
                }
                finally {
                    $document.Dispose()
                }
                $hmac = [System.Security.Cryptography.HMACSHA256]::new($keyBytes)
                $signature | Should -BeExactly ('HMACSHA256:' + [System.Convert]::ToHexString($hmac.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($bodyText))).ToLowerInvariant())
                $hmac.Dispose()
                $body = $bodyText | ConvertFrom-Json
                $body.keyId | Should -BeExactly 'k-7C2E91'
                $body.contentHash | Should -BeExactly 'ABC123'
                $body.nonce | Should -BeExactly $result.Nonce
                $bodyText | Should -Match '"collectedAt": "\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ"'
                @($body.requests.outcome) | Should -Be @('Open', 'Fulfilled', 'Error', 'NotChecked')
                @($body.requests[0].observed.computerName) | Should -Be @('N1', 'N2')
            }
        }

        It 'Writes the file unsigned without a key' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                $package = [pscustomobject]@{ Definition = @{ DefinitionName = 'WP16'; Version = 2 }; ContentHash = 'ABC123' }

                $result = ConvertTo-SqlInstallCheckResult -Package $package -Prerequisite @() -Request @() -ResultKey $null

                $result.Signed | Should -BeFalse
                ($result.Text | ConvertFrom-Json).signature | Should -BeExactly ''
                ($result.Text | ConvertFrom-Json).body.status | Should -BeExactly 'Fulfilled'
            }
        }
    }

    Context 'Inventory' {
        It 'Reads the version of <Name> from the start of its procedure' -ForEach @(
            @{ Name = 'MaintenanceSolution'; Text = "--// Source:  https://ola.hallengren.com //--`n--// Version: 2025-09-21 18:01:00 //--"; Expected = '2025-09-21' }
            @{ Name = 'WhoIsActive'; Text = "/*`n Who Is Active? v12.00 (2021-11-10)`n*/"; Expected = '12.00' }
            @{ Name = 'FirstResponderKit'; Text = "AS`nSET NOCOUNT ON;`nSELECT @Version = '8.26', @VersionDate = '20251001';"; Expected = '8.26' }
            @{ Name = 'WhoIsActive'; Text = 'CREATE PROCEDURE dbo.sp_WhoIsActive AS SELECT 1;'; Expected = '' }
        ) {
            InModuleScope -ModuleName 'SqlInstall' -Parameters @{ Name = $Name; Text = $Text; Expected = $Expected } -ScriptBlock {
                param ($Name, $Text, $Expected)
                Get-SqlInstallToolVersion -Name $Name -Definition $Text | Should -BeExactly $Expected
            }
        }

        It 'Collects the operating system, SSMS, and each instance with its tools' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Open-SqlInstallSession -MockWith { 'session' }
                Mock -CommandName Remove-PSSession -RemoveParameterType Session -MockWith { }
                Mock -CommandName Invoke-Command -RemoveParameterType Session -MockWith {
                    [pscustomobject]@{
                        Os        = 'Windows Server 2025 Datacenter'
                        OsBuild   = 26100
                        Ssms      = @('22.13.2', '22.13.2')
                        Instances = @(
                            [pscustomobject]@{ Name = 'MSSQLSERVER'; Build = '17.0.4005.7'; Edition = 'Developer Edition'; Port = '1433' }
                            [pscustomobject]@{ Name = 'ERP'; Build = '16.0.4175.1'; Edition = 'Standard Edition'; Port = '' }
                        )
                    }
                }
                Mock -CommandName Connect-DbaInstance -MockWith { [pscustomobject]@{ Name = $SqlInstance } }
                Mock -CommandName Invoke-DbaQuery -MockWith {
                    [pscustomobject]@{
                        Build               = '17.0.4015.4'
                        Edition             = 'Developer Edition (64-bit)'
                        ProductLevel        = 'RTM'
                        UpdateLevel         = 'CU2'
                        MaintenanceSolution = '--// Version: 2025-09-21 //--'
                        WhoIsActive         = 'Who Is Active? v12.00'
                        FirstResponderKit   = [System.DBNull]::Value
                    }
                }
                $node = @{ ComputerName = 'SQLN1'; Settings = @{ instanceName = 'MSSQLSERVER'; tcpPort = 14336; tlsThumbprint = 'AB12' } }

                $entry = Get-SqlInstallNodeInventory -Node $node

                $entry['computerName'] | Should -BeExactly 'SQLN1'
                $entry['os'] | Should -BeExactly 'Windows Server 2025 Datacenter'
                $entry['osBuild'] | Should -Be 26100
                @($entry['ssms'] | ForEach-Object -Process { $_['version'] }) | Should -Be @('22.13.2')
                $entry['error'] | Should -BeExactly ''
                $entry['instances'].Count | Should -Be 2
                $entry['instances'][0]['build'] | Should -BeExactly '17.0.4015.4'
                $entry['instances'][0]['level'] | Should -BeExactly 'RTM-CU2'
                @($entry['instances'][0]['tools'] | ForEach-Object -Process { "$($_['name'])=$($_['version'])" }) | Should -Be @('MaintenanceSolution=2025-09-21', 'WhoIsActive=12.00')
                $entry['instances'][1]['build'] | Should -BeExactly '16.0.4175.1'
                $entry['instances'][1]['error'] | Should -BeLike '*no TCP port*'
                # The package's instance on the package's port, validating its certificate.
                Should -Invoke -CommandName Connect-DbaInstance -Times 1 -Exactly -ParameterFilter { $SqlInstance -eq 'SQLN1,14336' -and -not $TrustServerCertificate }
                Should -Invoke -CommandName Remove-PSSession -Times 1 -Exactly
            }
        }

        It 'Returns a node it cannot reach with the error' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Open-SqlInstallSession -MockWith { throw 'WinRM cannot complete the operation.' }

                $entry = Get-SqlInstallNodeInventory -Node @{ ComputerName = 'SQLN9'; Settings = @{} }

                $entry['error'] | Should -BeLike 'Not collected: WinRM cannot complete*'
                $entry['instances'].Count | Should -Be 0
            }
        }

        It 'Signs the inventory like a check result' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                $keyBytes = [byte[]](1..32)
                $package = [pscustomobject]@{ Definition = @{ DefinitionName = 'WP17'; Version = 3 }; ContentHash = 'ABC123' }
                $entries = @([ordered]@{ computerName = 'SQLN1'; os = 'W'; osBuild = 1; ssms = @([ordered]@{ version = '22.13.2' }); instances = @(); error = '' })

                $result = ConvertTo-SqlInstallInventory -Package $package -Inventory $entries -ResultKey ([pscustomobject]@{ KeyId = 'k-7C2E91'; Key = $keyBytes })

                $result.Signed | Should -BeTrue
                $document = [System.Text.Json.JsonDocument]::Parse($result.Text)
                try {
                    $document.RootElement.GetProperty('format').GetString() | Should -BeExactly 'SqlWizardInventory/1'
                    $bodyText = $document.RootElement.GetProperty('body').GetRawText()
                    $signature = $document.RootElement.GetProperty('signature').GetString()
                }
                finally {
                    $document.Dispose()
                }
                $hmac = [System.Security.Cryptography.HMACSHA256]::new($keyBytes)
                $signature | Should -BeExactly ('HMACSHA256:' + [System.Convert]::ToHexString($hmac.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($bodyText))).ToLowerInvariant())
                $hmac.Dispose()
                $body = $bodyText | ConvertFrom-Json
                $body.contentHash | Should -BeExactly 'ABC123'
                $body.nonce | Should -BeExactly $result.Nonce
                $body.keyId | Should -BeExactly 'k-7C2E91'
                $body.nodes[0].ssms[0].version | Should -BeExactly '22.13.2'
            }
        }

        It 'Writes the inventory file and never fails the run' {
            InModuleScope -ModuleName 'SqlInstall' -Parameters @{ RunRoot = (Join-Path -Path $TestDrive -ChildPath 'inventory-run') } -ScriptBlock {
                param ($RunRoot)
                Mock -CommandName Write-PSFMessage -MockWith { }
                Mock -CommandName Get-SqlInstallNodeInventory -MockWith { [ordered]@{ computerName = $Node['ComputerName']; os = ''; osBuild = 0; ssms = @(); instances = @(); error = '' } }
                $package = [pscustomobject]@{ Definition = @{ DefinitionName = 'WP17'; Version = 3 }; ContentHash = 'ABC123' }

                $path = Save-SqlInstallInventory -Package $package -Node @(@{ ComputerName = 'SQLN1' }) -RunRoot $RunRoot -RunId '20261228-101530' -ResultKey $null

                $path | Should -Be (Join-Path -Path $RunRoot -ChildPath 'results\inventory-20261228-101530.json')
                (Get-Content -LiteralPath $path -Raw | ConvertFrom-Json).body.nodes[0].computerName | Should -BeExactly 'SQLN1'
                Should -Invoke -CommandName Write-PSFMessage -ParameterFilter { $Message -like 'Inventory: SQLN1 no SSMS, no instance, 0 tool(s)' }
                Should -Invoke -CommandName Write-PSFMessage -ParameterFilter { $Message -like '*unsigned*' }

                Mock -CommandName Get-SqlInstallNodeInventory -MockWith { throw 'boom' }
                Save-SqlInstallInventory -Package $package -Node @(@{ ComputerName = 'SQLN1' }) -RunRoot $RunRoot -RunId 'x' -ResultKey $null | Should -BeNullOrEmpty
                Should -Invoke -CommandName Write-PSFMessage -ParameterFilter { $Message -like 'The inventory was not written: boom' }
            }
        }
    }

    Context 'Invoke-SqlInstall' {        BeforeEach {
            $script:runParameters = @{ PackagePath = $script:packagePath; RunRoot = (Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))) }
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Start-Transcript -MockWith { }
                Mock -CommandName Stop-Transcript -MockWith { }
                Mock -CommandName Open-SqlInstallLog -MockWith { 'SqlInstall-test-run' }
                Mock -CommandName Close-SqlInstallLog -MockWith { }
                Mock -CommandName Import-SqlInstallRequiredModule -MockWith { }
                Mock -CommandName Resolve-SqlInstallSecret -MockWith { [pscustomobject]@{} }
                Mock -CommandName Invoke-SqlInstallNode -MockWith { [pscustomobject]@{ PSTypeName = 'SqlInstall.NodeResult'; ComputerName = 'SQLN1'; Status = 'Succeeded'; Changed = 2; Error = $null; Steps = @() } }
                Mock -CommandName Invoke-SqlInstallValidation -MockWith { [pscustomobject]@{ ComputerName = 'SQLN1'; Passed = 7; Failed = 0 } }
                Mock -CommandName Get-SqlInstallResultKey -MockWith { }
                Mock -CommandName Get-SqlInstallNodeInventory -MockWith { [ordered]@{ computerName = $Node['ComputerName']; os = ''; osBuild = 0; ssms = @(); instances = @(); error = '' } }
            }
        }

        It 'Succeeds and validates every node' {
            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters $script:runParameters -ScriptBlock {
                param ($PackagePath, $RunRoot)
                Invoke-SqlInstall -PackagePath $PackagePath -RunRoot $RunRoot
            }

            $result.Status | Should -Be 'Succeeded'
            $result.Changed | Should -Be 2
            $result.Validation.Passed | Should -Be 7
            $result.InventoryPath | Should -BeLike (Join-Path -Path $script:runParameters.RunRoot -ChildPath 'results\inventory-*.json')
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Should -Invoke -CommandName Import-SqlInstallRequiredModule -Times 1 -Exactly -ParameterFilter { $RequiredModules.dbatools }
                Should -Invoke -CommandName Invoke-SqlInstallValidation -Times 1 -Exactly
            }
        }

        It 'Skips validation with -WhatIf' {
            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters $script:runParameters -ScriptBlock {
                param ($PackagePath, $RunRoot)
                Invoke-SqlInstall -PackagePath $PackagePath -RunRoot $RunRoot -WhatIf
            }

            $result.Preview | Should -BeTrue
            $result.InventoryPath | Should -BeNullOrEmpty
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Should -Invoke -CommandName Get-SqlInstallNodeInventory -Times 0 -Exactly
                Should -Invoke -CommandName Invoke-SqlInstallNode -Times 1 -Exactly -ParameterFilter { [bool]$PesterBoundParameters['WhatIf'] }
                Should -Invoke -CommandName Invoke-SqlInstallValidation -Times 0 -Exactly
            }
        }

        It 'Fails when <Name>' -ForEach @(
            @{ Name = 'a node fails'; NodeStatus = 'Failed'; FailedTests = 0 }
            @{ Name = 'an end-state test fails'; NodeStatus = 'Succeeded'; FailedTests = 1 }
        ) {
            InModuleScope -ModuleName 'SqlInstall' -Parameters @{ NodeStatus = $NodeStatus; FailedTests = $FailedTests } -ScriptBlock {
                param ($NodeStatus, $FailedTests)
                $script:nodeStatus = $NodeStatus
                $script:failedTests = $FailedTests
                Mock -CommandName Invoke-SqlInstallNode -MockWith { [pscustomobject]@{ PSTypeName = 'SqlInstall.NodeResult'; ComputerName = 'SQLN1'; Status = $script:nodeStatus; Changed = 0; Error = 'x'; Steps = @() } }
                Mock -CommandName Invoke-SqlInstallValidation -MockWith { [pscustomobject]@{ ComputerName = 'SQLN1'; Passed = 6; Failed = $script:failedTests } }
            }

            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters $script:runParameters -ScriptBlock {
                param ($PackagePath, $RunRoot)
                Invoke-SqlInstall -PackagePath $PackagePath -RunRoot $RunRoot
            }

            $result.Status | Should -Be 'Failed'
        }

        It 'Fails when a resolved secret appears in a log' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Resolve-SqlInstallSecret -MockWith {
                    $Cache['SqlSaPassword'] = [System.Net.NetworkCredential]::new('', 'Leaked-Value-42').SecurePassword
                    [pscustomobject]@{}
                }
                Mock -CommandName Invoke-SqlInstallNode -MockWith {
                    Set-Content -LiteralPath (Join-Path -Path $RunRoot -ChildPath 'logs\SQLN1.jsonl') -Value '{"Message":"Leaked-Value-42"}'
                    [pscustomobject]@{ PSTypeName = 'SqlInstall.NodeResult'; ComputerName = 'SQLN1'; Status = 'Succeeded'; Changed = 0; Error = $null; Steps = @() }
                }
            }

            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters $script:runParameters -ScriptBlock {
                param ($PackagePath, $RunRoot)
                Invoke-SqlInstall -PackagePath $PackagePath -RunRoot $RunRoot
            }

            $result.Status | Should -Be 'Failed'
            $result.LogFindings.Rule | Should -Contain 'ResolvedSecret'
        }

        It 'Runs the first node alone first when a step runs once, and starts no other node when it fails' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Import-SqlInstallPackage -MockWith {
                    [pscustomobject]@{
                        Path            = 'C:\Package'
                        ContentHash     = 'ABC'
                        Definition      = @{ DefinitionName = 'Cluster'; Version = 1; Topology = 'FCI' }
                        Nodes           = @(@{ ComputerName = 'SQLN1'; NodeOrder = 2; Settings = @{} }, @{ ComputerName = 'SQLN0'; NodeOrder = 1; Settings = @{} })
                        RequiredModules = @{}
                        Steps           = @([pscustomobject]@{ Name = 'Role'; Phase = 'Cluster'; Scope = 'Cluster' })
                    }
                }
                Mock -CommandName Invoke-SqlInstallNode -MockWith { [pscustomobject]@{ PSTypeName = 'SqlInstall.NodeResult'; ComputerName = $Node['ComputerName']; Status = 'Failed'; Changed = 0; Error = 'x'; Steps = @() } }
                Mock -CommandName Write-PSFMessage -MockWith { }
            }

            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters $script:runParameters -ScriptBlock {
                param ($PackagePath, $RunRoot)
                Invoke-SqlInstall -PackagePath $PackagePath -RunRoot $RunRoot
            }

            $result.Status | Should -Be 'Failed'
            $result.Nodes.ComputerName | Should -Be @('SQLN0', 'SQLN1')
            $result.Nodes[1].Error | Should -BeLike 'Not started: the first node SQLN0 failed*'
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Should -Invoke -CommandName Invoke-SqlInstallNode -Times 1 -Exactly -ParameterFilter { $Node['ComputerName'] -eq 'SQLN0' }
                Should -Invoke -CommandName Invoke-SqlInstallNode -Times 1 -Exactly
            }
        }

        It 'Waits for the owner teams and changes nothing while a request is open' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Invoke-SqlInstallPrerequisite -MockWith { [pscustomobject]@{ PSTypeName = 'SqlInstall.PrerequisiteResult'; ComputerName = 'SQLN1'; Step = 'GmsaAccount'; OwnerTeam = 'AD'; Mode = 'Handoff'; Status = 'Open'; Message = 'Waiting for the AD team: Create the gMSA.' } }
                Mock -CommandName Write-PSFMessage -MockWith { }
            }

            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters $script:runParameters -ScriptBlock {
                param ($PackagePath, $RunRoot)
                Invoke-SqlInstall -PackagePath $PackagePath -RunRoot $RunRoot
            }

            $result.Status | Should -BeExactly 'Waiting'
            $result.Prerequisites.Count | Should -Be 1
            $result.InventoryPath | Should -Not -BeNullOrEmpty
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Should -Invoke -CommandName Invoke-SqlInstallNode -Times 0 -Exactly
                Should -Invoke -CommandName Invoke-SqlInstallValidation -Times 0 -Exactly
                Should -Invoke -CommandName Write-PSFMessage -ParameterFilter { $Message -like 'Waiting: 1 open request(s) for the team(s) AD*prerequisites/requests.md*' }
            }
        }

        It 'Goes on in the preview with an open request' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Invoke-SqlInstallPrerequisite -MockWith { [pscustomobject]@{ PSTypeName = 'SqlInstall.PrerequisiteResult'; ComputerName = 'SQLN1'; Step = 'GmsaAccount'; OwnerTeam = 'AD'; Mode = 'Handoff'; Status = 'Open'; Message = 'x' } }
            }

            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters $script:runParameters -ScriptBlock {
                param ($PackagePath, $RunRoot)
                Invoke-SqlInstall -PackagePath $PackagePath -RunRoot $RunRoot -WhatIf
            }

            $result.Status | Should -BeExactly 'Succeeded'
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Should -Invoke -CommandName Invoke-SqlInstallNode -Times 1 -Exactly
            }
        }

        It 'Fails and changes nothing when the stage cannot check a step' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Invoke-SqlInstallPrerequisite -MockWith { [pscustomobject]@{ PSTypeName = 'SqlInstall.PrerequisiteResult'; ComputerName = 'SQLN1'; Step = 'GmsaAccount'; OwnerTeam = 'AD'; Mode = 'Verify'; Status = 'Error'; Message = 'The check failed: x' } }
                Mock -CommandName Write-PSFMessage -MockWith { }
            }

            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters $script:runParameters -ScriptBlock {
                param ($PackagePath, $RunRoot)
                Invoke-SqlInstall -PackagePath $PackagePath -RunRoot $RunRoot
            }

            $result.Status | Should -BeExactly 'Failed'
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Should -Invoke -CommandName Invoke-SqlInstallNode -Times 0 -Exactly
            }
        }

        It 'Writes the result of -CheckOnly to the results folder and runs no node' {
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Mock -CommandName Invoke-SqlInstallPrerequisite -MockWith { [pscustomobject]@{ PSTypeName = 'SqlInstall.PrerequisiteResult'; ComputerName = 'SQLN1'; Step = 'GmsaAccount'; OwnerTeam = 'AD'; Mode = 'Handoff'; Status = 'Fulfilled'; Message = $null } }
                Mock -CommandName Get-SqlInstallResultKey -MockWith { [pscustomobject]@{ KeyId = 'k-7C2E91'; Key = [byte[]](1..32) } }
            }

            $result = InModuleScope -ModuleName 'SqlInstall' -Parameters $script:runParameters -ScriptBlock {
                param ($PackagePath, $RunRoot)
                Invoke-SqlInstall -PackagePath $PackagePath -RunRoot $RunRoot -CheckOnly
            }

            $result.Status | Should -BeExactly 'Succeeded'
            $result.CheckOnly | Should -BeTrue
            $result.PrerequisiteResultPath | Should -BeLike (Join-Path -Path $script:runParameters.RunRoot -ChildPath 'results\prerequisites-*.json')
            $saved = Get-Content -LiteralPath $result.PrerequisiteResultPath -Raw | ConvertFrom-Json
            $saved.signature | Should -BeLike 'HMACSHA256:*'
            $saved.body.status | Should -BeExactly 'Fulfilled'
            $saved.body.definitionName | Should -BeExactly 'Orchestrated'
            $saved.body.keyId | Should -BeExactly 'k-7C2E91'
            $saved.body.results[0].step | Should -BeExactly 'GmsaAccount'
            # The inventory of -CheckOnly, signed with the same key, read once.
            $inventory = Get-Content -LiteralPath $result.InventoryPath -Raw | ConvertFrom-Json
            $inventory.format | Should -BeExactly 'SqlWizardInventory/1'
            $inventory.signature | Should -BeLike 'HMACSHA256:*'
            $inventory.body.nodes[0].computerName | Should -BeExactly 'SQLN1'
            InModuleScope -ModuleName 'SqlInstall' -ScriptBlock {
                Should -Invoke -CommandName Get-SqlInstallResultKey -Times 1 -Exactly
                Should -Invoke -CommandName Invoke-SqlInstallNode -Times 0 -Exactly
                Should -Invoke -CommandName Invoke-SqlInstallValidation -Times 0 -Exactly
            }
        }

        It 'Refuses a computer name that is not in the package' {
            InModuleScope -ModuleName 'SqlInstall' -Parameters $script:runParameters -ScriptBlock {
                param ($PackagePath, $RunRoot)
                { Invoke-SqlInstall -PackagePath $PackagePath -RunRoot $RunRoot -ComputerName 'OTHER' } | Should -Throw '*no node named OTHER*'
            }
        }

        It 'Takes the default run folder from the setting SqlInstall.RunRoot' {
            $configuredRoot = Join-Path -Path $TestDrive -ChildPath 'configured-runs'
            $original = Get-PSFConfigValue -FullName 'SqlInstall.RunRoot'
            Set-PSFConfig -FullName 'SqlInstall.RunRoot' -Value $configuredRoot
            try {
                $result = InModuleScope -ModuleName 'SqlInstall' -Parameters @{ PackagePath = $script:packagePath } -ScriptBlock {
                    param ($PackagePath)
                    Invoke-SqlInstall -PackagePath $PackagePath
                }
            }
            finally {
                Set-PSFConfig -FullName 'SqlInstall.RunRoot' -Value $original
            }

            $result.RunRoot | Should -Be (Join-Path -Path $configuredRoot -ChildPath 'Orchestrated-v1')
        }
    }

    Context 'Open-SqlInstallLog and Close-SqlInstallLog' {
        It 'Writes each node''s messages, also from thread jobs, to its own JSON lines file and releases the files' {
            $logRoot = Join-Path -Path $TestDrive -ChildPath 'psf-logs'
            $modulePath = (Get-Module -Name 'SqlInstall').Path -replace '\.psm1$', '.psd1'

            InModuleScope -ModuleName 'SqlInstall' -Parameters @{ LogRoot = $logRoot; ModulePath = $modulePath } -ScriptBlock {
                param ($LogRoot, $ModulePath)
                Mock -CommandName Open-SqlInstallSession -MockWith { throw 'unreachable' }
                # Logging is asynchronous: flush what earlier tests queued before the instances start.
                Wait-PSFMessage
                $instances = @(Open-SqlInstallLog -LogRoot $LogRoot -ComputerName 'SQLA', 'SQLB' -RunId 'test')
                $instances.Count | Should -Be 3

                # A real module function logs, as in a run: the node end message of SQLA.
                $package = [pscustomobject]@{ ContentHash = 'ABC'; Definition = @{}; Steps = @() }
                $null = Invoke-SqlInstallNode -Package $package -Node @{ ComputerName = 'SQLA'; Settings = @{} } -Secrets ([pscustomobject]@{}) -RunRoot (Join-Path -Path $LogRoot -ChildPath 'run')
                # A thread job imports the module again, like the parallel node jobs of a run.
                Start-ThreadJob -ArgumentList $ModulePath -ScriptBlock {
                    param ($Path)
                    Import-Module -Name $Path
                    Write-PSFMessage -Level Verbose -Message 'step on B' -ModuleName 'SqlInstall' -Tag 'SQLB', 'Step' -Data @{ Event = 'Step'; Step = 'Instance' }
                } | Receive-Job -Wait -AutoRemoveJob

                Close-SqlInstallLog -InstanceName $instances -LogRoot $LogRoot
            }

            $nodeA = @(Get-Content -LiteralPath (Join-Path -Path $logRoot -ChildPath 'SQLA.jsonl') | ConvertFrom-Json)
            $nodeB = @(Get-Content -LiteralPath (Join-Path -Path $logRoot -ChildPath 'SQLB.jsonl') | ConvertFrom-Json)
            $run = @(Get-Content -LiteralPath (Join-Path -Path $logRoot -ChildPath 'run-test.jsonl') | ConvertFrom-Json)
            $nodeA.Data.Event | Should -Be @('NodeEnd')
            $nodeA[0].Data.Status | Should -Be 'Failed'
            $nodeB.Message | Should -Be @('step on B')
            $run.Data.Event | Sort-Object | Should -Be @('NodeEnd', 'Step')
            { Remove-Item -LiteralPath $logRoot -Recurse -ErrorAction Stop } | Should -Not -Throw
        }
    }
}
