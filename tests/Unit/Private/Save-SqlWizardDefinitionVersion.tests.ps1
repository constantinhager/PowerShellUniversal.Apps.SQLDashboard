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
Describe 'Save-SqlWizardDefinitionVersion' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeEach {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath "$([guid]::NewGuid()).db")
        $script:definitionId = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            (New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'SQL-Save' -Owner 'x').Id
        }
    }

    It 'Adds a new version on every save and keeps the earlier ones unchanged' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:definitionId } -ScriptBlock {
            param ($Data, $Id)
            $first = Save-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $Id -Topology Standalone -SqlVersion '2022' -Answers @{ maxDop = 4 } -Node @(@{ ComputerName = 'SQL1' })
            $second = Save-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $Id -Topology Standalone -SqlVersion '2022' -Answers @{ maxDop = 8 } -Node @(@{ ComputerName = 'SQL1' })

            $first.Version | Should -Be 1
            $second.Version | Should -Be 2
            (Get-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -Id $first.Id).Answers.maxDop | Should -Be 4
        }
    }

    It 'Removes the caller''s draft of the definition' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:definitionId } -ScriptBlock {
            param ($Data, $Id)
            Set-SqlWizardDefinitionDraft -Context $Data.ContosoAuthor -DefinitionId $Id -CurrentStep 5 -Answers @{ maxDop = 4 }
            $null = Save-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $Id -Topology Standalone -SqlVersion '2022' -Answers @{ maxDop = 4 } -Node @(@{ ComputerName = 'SQL1' })

            Get-SqlWizardDefinitionDraft -Context $Data.ContosoAuthor -DefinitionId $Id | Should -BeNullOrEmpty
        }
    }

    It 'Stores the nodes in the given order' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:definitionId } -ScriptBlock {
            param ($Data, $Id)
            $version = Save-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $Id -Topology AG -SqlVersion '2022' -Answers @{} -Node @(@{ ComputerName = 'SQL2' }, @{ ComputerName = 'SQL1'; MemoryGB = 64 })

            $version.Nodes.ComputerName | Should -Be @('SQL2', 'SQL1')
            $version.Nodes[1].NodeOrder | Should -Be 2
            $version.Nodes[1].MemoryGB | Should -Be 64
        }
    }

    It 'Refuses a reader' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:definitionId } -ScriptBlock {
            param ($Data, $Id)
            { Save-SqlWizardDefinitionVersion -Context $Data.ContosoReader -DefinitionId $Id -Topology Standalone -SqlVersion '2022' -Answers @{} -Node @(@{ ComputerName = 'SQL1' }) } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }

    It 'Saves nothing when the SQL Server version is unknown' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:definitionId } -ScriptBlock {
            param ($Data, $Id)
            { Save-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $Id -Topology Standalone -SqlVersion '2008' -Answers @{} -Node @(@{ ComputerName = 'SQL1' }) } | Should -Throw '*FOREIGN KEY constraint failed*'
        }
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table DefinitionVersion | Should -Be 0
    }

    It 'Leaves saved versions and their nodes unchangeable in the database' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:definitionId } -ScriptBlock {
            param ($Data, $Id)
            $version = Save-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $Id -Topology Standalone -SqlVersion '2022' -Answers @{} -Node @(@{ ComputerName = 'SQL1' })
            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                { Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'UPDATE DefinitionVersion SET Answers = ''{}'' WHERE Id = $Id;' -Parameter @{ Id = $version.Id } } | Should -Throw '*immutable*'
                { Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'DELETE FROM Node;' } | Should -Throw '*immutable*'
            }
            finally {
                $connection.Dispose()
            }
        }
    }
}
