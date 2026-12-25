BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Compare-SqlWizardDefinition' -Tag 'Unit' {
    BeforeAll {
        $script:previous = [pscustomobject]@{
            Topology   = 'Standalone'
            SqlVersion = '2022'
            Answers    = @{ maxMemoryMB = 57344; collation = 'Latin1_General_CI_AS'; tcpPort = 1433 }
            Nodes      = @(@{ ComputerName = 'SQL01'; MemoryGB = 64; LogicalCores = 8; Volumes = @(@{ Letter = 'S'; SizeGB = 40 }) })
        }
    }

    It 'Returns nothing when both states are equal' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Previous = $script:previous } -ScriptBlock {
            param ($Previous)
            @(Compare-SqlWizardDefinition -Previous $Previous -Current $Previous).Count | Should -Be 0
        }
    }

    It 'Returns nothing when a dictionary holds the same values in another key order' {
        $saved = [pscustomobject]@{ Topology = 'Standalone'; SqlVersion = '2022'; Answers = @{ engineAccount = [ordered]@{ type = 'Gmsa'; name = 'SQLWIZARD\sqlwp14$' } }; Nodes = @() }
        $draft = [pscustomobject]@{ Topology = 'Standalone'; SqlVersion = '2022'; Answers = @{ engineAccount = [ordered]@{ name = 'SQLWIZARD\sqlwp14$'; type = 'Gmsa' } }; Nodes = @() }
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Previous = $saved; Current = $draft } -ScriptBlock {
            param ($Previous, $Current)
            @(Compare-SqlWizardDefinition -Previous $Previous -Current $Current).Count | Should -Be 0
            @(Compare-SqlWizardDefinition -Previous $Previous -Current $Current -Detail).Count | Should -Be 0
        }
    }

    It 'Lists changed, added, and removed answers and nodes' {
        $current = [pscustomobject]@{
            Topology   = 'Standalone'
            SqlVersion = '2022'
            Answers    = @{ maxMemoryMB = 58368; collation = 'Latin1_General_CI_AS'; maxDop = 4 }
            Nodes      = @(
                @{ ComputerName = 'SQL01'; MemoryGB = 64; LogicalCores = 8; Volumes = @(@{ Letter = 'S'; SizeGB = 80 }) }
                @{ ComputerName = 'SQL02'; MemoryGB = 64; LogicalCores = 8; Volumes = @() }
            )
        }

        $changes = InModuleScope -ModuleName $script:moduleName -Parameters @{ Previous = $script:previous; Current = $current } -ScriptBlock {
            param ($Previous, $Current)
            Compare-SqlWizardDefinition -Previous $Previous -Current $Current
        }

        $changes | Should -Contain '~ maxMemoryMB 57344 -> 58368'
        $changes | Should -Contain '+ maxDop 4'
        $changes | Should -Contain '- tcpPort 1433'
        $changes | Should -Contain '+ node SQL02'
        @($changes | Where-Object -FilterScript { $_ -like '~ node SQL01 *' }).Count | Should -Be 1
    }

    It 'Lists a changed profile choice, profile values, and baseline values when both states carry layers' {
        $layer = {
            param ($LayerName, $ProfileId, $ProfileName, $Settings)
            [pscustomobject]@{ LayerId = $LayerName; LayerName = $LayerName; ProfileId = $ProfileId; ProfileName = $ProfileName; Settings = $Settings }
        }
        $previous = $script:previous.PSObject.Copy()
        $previous | Add-Member -NotePropertyName 'Layers' -NotePropertyValue ([pscustomobject]@{
                Baseline = @{ costThreshold = 50 }
                Profiles = @(
                    (& $layer 'Environment' 'p1' 'Prod' @{ maxDop = 4 })
                    (& $layer 'Application' 'a1' 'ERP' @{})
                    (& $layer 'Site' 's1' 'Berlin' @{})
                )
            })
        $current = $script:previous.PSObject.Copy()
        $current | Add-Member -NotePropertyName 'Layers' -NotePropertyValue ([pscustomobject]@{
                Baseline = @{ costThreshold = 75 }
                Profiles = @(
                    (& $layer 'Environment' 'p1' 'Prod' @{ maxDop = 8 })
                    (& $layer 'Application' 'a2' 'CRM' @{})
                    (& $layer 'Team' 't1' 'Finance' @{})
                )
            })

        $changes = InModuleScope -ModuleName $script:moduleName -Parameters @{ Previous = $previous; Current = $current } -ScriptBlock {
            param ($Previous, $Current)
            Compare-SqlWizardDefinition -Previous $Previous -Current $Current
        }

        $changes | Should -Be @(
            '~ baseline costThreshold 50 -> 75'
            '~ Environment Prod maxDop 4 -> 8'
            '~ profile Application ERP -> CRM'
            '- profile Site Berlin'
            '+ profile Team Finance'
        )
    }

    Context 'With -Detail' {
        BeforeAll {
            $script:layer = {
                param ($LayerName, $ProfileId, $ProfileName, $Settings)
                [pscustomobject]@{ LayerId = $LayerName; LayerName = $LayerName; ProfileId = $ProfileId; ProfileName = $ProfileName; Origin = "$LayerName $ProfileName"; Settings = $Settings }
            }
            $script:newState = {
                param ($Answers, $Profiles, $Baseline = @{}, $Nodes = @(@{ ComputerName = 'SQL01'; MemoryGB = 64; LogicalCores = 8; Volumes = @() }))
                [pscustomobject]@{
                    Topology   = 'Standalone'
                    SqlVersion = '2022'
                    Answers    = $Answers
                    Nodes      = $Nodes
                    Layers     = [pscustomobject]@{ Baseline = $Baseline; Profiles = @($Profiles) }
                }
            }
            $script:compareDetail = {
                param ($Previous, $Current)
                InModuleScope -ModuleName $script:moduleName -Parameters @{ Previous = $Previous; Current = $Current } -ScriptBlock {
                    param ($Previous, $Current)
                    Compare-SqlWizardDefinition -Previous $Previous -Current $Current -Detail
                }
            }
        }

        It 'Returns nothing when both states are equal' {
            $state = & $script:newState @{ tcpPort = 1433 } @()
            @(& $script:compareDetail $state $state).Count | Should -Be 0
        }

        It 'Shows a value a newly chosen profile sets with that profile as its source' {
            $previous = & $script:newState @{ tcpPort = 1433; installSsms = $false } @()
            $current = & $script:newState @{ tcpPort = 1433; installSsms = $false } @(& $script:layer 'Environment' 'p1' 'Prod' @{ tcpPort = 5000; installSsms = $true })

            $changes = @(& $script:compareDetail $previous $current)

            $port = $changes | Where-Object -Property Name -EQ 'tcpPort'
            $port.Kind | Should -Be 'Changed'
            $port.Label | Should -Be 'TCP port'
            $port.Before | Should -Be '1433'
            $port.After | Should -Be '5000'
            $port.From | Should -Be 'Environment Prod'
            $port.NoEffect | Should -Be ''
            ($changes | Where-Object -Property Name -EQ 'installSsms').After | Should -Be 'Yes'
            $choice = $changes | Where-Object -Property Name -EQ 'profile Environment'
            $choice.Kind | Should -Be 'Added'
            $choice.Label | Should -Be 'Profile Environment'
            $choice.After | Should -Be 'Prod'
        }

        It 'Shows a removed own value that a profile overrides as an own value with a note' {
            $profiles = @(& $script:layer 'Environment' 'p1' 'Prod' @{ tcpPort = 5000 })
            $previous = & $script:newState @{ tcpPort = 1433 } $profiles
            $current = & $script:newState @{} $profiles

            $changes = @(& $script:compareDetail $previous $current)

            $changes.Count | Should -Be 1
            $changes[0].Kind | Should -Be 'Removed'
            $changes[0].Label | Should -Be 'TCP port'
            $changes[0].NoEffect | Should -Be 'OwnValue'
            $changes[0].Winner | Should -Be 'Environment Prod'
            $changes[0].Before | Should -Be '1433'
            $changes[0].After | Should -Be ''
            $changes[0].From | Should -Be 'Environment Prod'
            $changes[0].Note | Should -Be 'Environment Prod sets the value that applies.'
        }

        It 'Lists answers, nodes, the baseline, and profile settings with readable labels and values' {
            $previous = & $script:newState @{ maxDop = 4; updatePath = '\\fs\cu\CU16' } @(
                (& $script:layer 'Environment' 'p1' 'Prod' @{ mediaMode = 'Copy'; costThreshold = 50 })
                (& $script:layer 'Site' 's1' 'Berlin' @{ costThreshold = 60 })
            ) @{ errorLogCount = 6 }
            $current = & $script:newState @{ maxDop = 8 } @(
                (& $script:layer 'Environment' 'p1' 'Prod' @{ mediaMode = 'CredSSP'; costThreshold = 75 })
                (& $script:layer 'Site' 's1' 'Berlin' @{ costThreshold = 60 })
            ) @{ errorLogCount = 10 } @(
                @{ ComputerName = 'SQL01'; MemoryGB = 64; LogicalCores = 8; Volumes = @() }
                @{ ComputerName = 'SQL02'; MemoryGB = 32; LogicalCores = 4; Volumes = @(@{ Letter = 'D'; SizeGB = 100 }) }
            )

            $changes = @(& $script:compareDetail $previous $current)

            $maxDop = $changes | Where-Object -Property Name -EQ 'maxDop'
            $maxDop.Label | Should -Be 'Max degree of parallelism'
            $maxDop.From | Should -Be 'Definition'
            $update = $changes | Where-Object -Property Name -EQ 'updatePath'
            $update.Kind | Should -Be 'Removed'
            $update.From | Should -Be ''
            $node = $changes | Where-Object -Property Name -EQ 'node SQL02'
            $node.Kind | Should -Be 'Added'
            $node.After | Should -Be '32 GB, 4 cores, D: 100 GB'
            $baseline = $changes | Where-Object -Property Name -EQ 'baseline errorLogCount'
            $baseline.Label | Should -Be 'Error log files (baseline)'
            $baseline.From | Should -Be 'Baseline'
            $media = $changes | Where-Object -Property Name -EQ 'Environment Prod mediaMode'
            $media.Before | Should -Be 'Copy to each node'
            $media.From | Should -Be 'Environment Prod'
            $media.Note | Should -Be ''
            $media.Label | Should -Be 'Setup media access (Environment Prod)'
            $media.NoEffect | Should -Be ''
            $hidden = $changes | Where-Object -Property Name -EQ 'Environment Prod costThreshold'
            $hidden.After | Should -Be '75'
            $hidden.Note | Should -Be 'Site Berlin sets the value that applies.'
            $hidden.Label | Should -Be 'Cost threshold for parallelism'
            $hidden.NoEffect | Should -Be 'LaterProfile'
            $hidden.Winner | Should -Be 'Site Berlin'
            @($changes | Where-Object -Property Name -EQ 'costThreshold').Count | Should -Be 0
        }
    }
}