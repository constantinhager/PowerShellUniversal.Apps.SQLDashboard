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
}