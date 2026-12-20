BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The bundled native SQLite library is the Windows x64 build.
Describe 'Get-SqlWizardEffectiveConfiguration' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'effective.db')
        $script:answers = New-SqlWizardTestAnswers
        $script:versions = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Answers = $script:answers } -ScriptBlock {
            param ($Data, $Answers)
            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'UPDATE BaselineProfile SET Settings = $Settings;' -Parameter @{ Settings = '{"costThreshold":50,"errorLogCount":30,"maxDop":6}' }
            }
            finally {
                $connection.Dispose()
            }
            $environmentLayer = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $siteLayer = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Site' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $environmentLayer.Id -Name 'Prod' -Settings @{ errorLogCount = 60; mediaMode = 'CredSsp' } -Confirm:$false
            $berlin = New-SqlWizardProfile -Context $Data.Admin -LayerId $siteLayer.Id -Name 'Berlin' -Settings @{ tempDbFileSizeMB = 2048 } -Confirm:$false

            $withSite = New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'SQL-Berlin' -Owner 'x' -ProfileId $prod.Id, $berlin.Id
            $nodes = @(
                @{ ComputerName = 'SQLBER1'; MemoryGB = 32; LogicalCores = 16; Overrides = @{ maxDop = 4 } }
                @{ ComputerName = 'SQLBER2' }
            )
            @{
                WithSite = Save-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $withSite.Id -Topology Standalone -SqlVersion '2022' -Answers $Answers -Node $nodes -ProfileId $prod.Id, $berlin.Id
                ProdId   = $prod.Id
            }
        }
        $script:versions.WithoutSite = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'SQL-NoSite'
    }

    It 'Merges baseline, the chosen profiles, definition, and node into each node''s settings' {
        $nodes = @(InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:versions.WithSite.Id } -ScriptBlock {
                param ($Data, $Id)
                Get-SqlWizardEffectiveConfiguration -Context $Data.ContosoReader -DefinitionVersionId $Id
            })

        $nodes.ComputerName | Should -Be @('SQLBER1', 'SQLBER2')
        $first = $nodes[0]
        $first.Origin['costThreshold'] | Should -Be 'Baseline'
        $first.Settings['errorLogCount'] | Should -Be 60
        $first.Origin['errorLogCount'] | Should -Be 'Environment Prod'
        $first.Origin['tempDbFileSizeMB'] | Should -Be 'Site Berlin'
        $first.Origin['collation'] | Should -Be 'Definition'
        $first.Settings['maxDop'] | Should -Be 4
        $first.Origin['maxDop'] | Should -Be 'Node'
        $first.Settings['maxMemoryMB'] | Should -Be 25600
        $first.Origin['maxMemoryMB'] | Should -Be 'Computed'
        $first.Settings['mediaMode'] | Should -Be 'CredSsp'
    }

    It 'Keeps each node''s own facts and overrides' {
        $second = @(InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:versions.WithSite.Id } -ScriptBlock {
                param ($Data, $Id)
                Get-SqlWizardEffectiveConfiguration -Context $Data.ContosoReader -DefinitionVersionId $Id
            })[1]

        $second.Settings['maxDop'] | Should -Be 6
        $second.Origin['maxDop'] | Should -Be 'Baseline'
        $second.Origin['maxMemoryMB'] | Should -Be 'RunTime'
    }

    It 'Uses only the baseline and copies media when the definition has no site profile' {
        $node = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:versions.WithoutSite.Id } -ScriptBlock {
            param ($Data, $Id)
            Get-SqlWizardEffectiveConfiguration -Context $Data.ContosoReader -DefinitionVersionId $Id
        }

        $node.Settings['errorLogCount'] | Should -Be 30
        $node.Origin['mediaMode'] | Should -Be 'Default'
    }

    It 'Returns nothing for a version of another customer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:versions.WithSite.Id } -ScriptBlock {
            param ($Data, $Id)
            Get-SqlWizardEffectiveConfiguration -Context $Data.FabrikamAuthor -DefinitionVersionId $Id | Should -BeNullOrEmpty
        }
    }

    It 'Keeps the profile and baseline values the version was saved with' {
        $node = @(InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Versions = $script:versions } -ScriptBlock {
                param ($Data, $Versions)
                $null = Set-SqlWizardProfile -Context $Data.Admin -Id $Versions.ProdId -Settings @{ errorLogCount = 90 } -Confirm:$false
                $null = Set-SqlWizardBaselineProfile -Context $Data.Admin -Settings @{ costThreshold = 75 } -Confirm:$false
                Get-SqlWizardEffectiveConfiguration -Context $Data.ContosoReader -DefinitionVersionId $Versions.WithSite.Id
            })[0]

        $node.Settings['errorLogCount'] | Should -Be 60
        $node.Settings['costThreshold'] | Should -Be 50
        $node.Settings['mediaMode'] | Should -Be 'CredSsp'
    }
}