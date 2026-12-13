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
            $environmentId = [guid]::NewGuid().ToString()
            $siteId = [guid]::NewGuid().ToString()
            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'UPDATE BaselineProfile SET Settings = $Settings;' -Parameter @{ Settings = '{"costThreshold":50,"errorLogCount":30,"maxDop":6}' }
                $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'INSERT INTO EnvironmentProfile (Id, CustomerId, Name, Settings, MediaMode) VALUES ($Id, $CustomerId, ''Prod'', $Settings, ''CredSsp'');' -Parameter @{ Id = $environmentId; CustomerId = $Data.ContosoId; Settings = '{"errorLogCount":60}' }
                $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'INSERT INTO SiteProfile (Id, EnvironmentProfileId, Name, Settings) VALUES ($Id, $EnvironmentId, ''Berlin'', $Settings);' -Parameter @{ Id = $siteId; EnvironmentId = $environmentId; Settings = '{"tempDbFileSizeMB":2048}' }
            }
            finally {
                $connection.Dispose()
            }

            $withSite = New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'SQL-Berlin' -Owner 'x' -SiteProfileId $siteId
            $nodes = @(
                @{ ComputerName = 'SQLBER1'; MemoryGB = 32; LogicalCores = 16; Overrides = @{ maxDop = 4 } }
                @{ ComputerName = 'SQLBER2' }
            )
            @{
                WithSite = Save-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $withSite.Id -Topology Standalone -SqlVersion '2022' -Answers $Answers -Node $nodes
            }
        }
        $script:versions.WithoutSite = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'SQL-NoSite'
    }

    It 'Merges baseline, environment, site, definition, and node into each node''s settings' {
        $nodes = @(InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:versions.WithSite.Id } -ScriptBlock {
                param ($Data, $Id)
                Get-SqlWizardEffectiveConfiguration -Context $Data.ContosoReader -DefinitionVersionId $Id
            })

        $nodes.ComputerName | Should -Be @('SQLBER1', 'SQLBER2')
        $first = $nodes[0]
        $first.Origin['costThreshold'] | Should -Be 'Baseline'
        $first.Settings['errorLogCount'] | Should -Be 60
        $first.Origin['errorLogCount'] | Should -Be 'Environment'
        $first.Origin['tempDbFileSizeMB'] | Should -Be 'Site'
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
}
