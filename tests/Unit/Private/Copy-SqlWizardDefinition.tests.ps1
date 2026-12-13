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
Describe 'Copy-SqlWizardDefinition' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'copy.db')
        $script:source = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'SQL-Source'
    }

    It 'Creates a definition of the same customer whose version 1 has the source answers and nodes' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Source = $script:source } -ScriptBlock {
            param ($Data, $Source)
            $clone = Copy-SqlWizardDefinition -Context $Data.ContosoAuthor -DefinitionVersionId $Source.Id -Name 'SQL-Clone'
            $cloneVersion = Get-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $clone.Id

            $clone.CustomerId | Should -Be $Data.ContosoId
            $clone.Owner | Should -Be 'DBA team'
            $cloneVersion.Version | Should -Be 1
            $cloneVersion.Answers.collation | Should -Be 'Latin1_General_CI_AS'
            $cloneVersion.Nodes[0].Volumes[0].SizeGB | Should -Be 40
        }
    }

    It 'Refuses a reader' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Source = $script:source } -ScriptBlock {
            param ($Data, $Source)
            { Copy-SqlWizardDefinition -Context $Data.ContosoReader -DefinitionVersionId $Source.Id -Name 'SQL-ReaderClone' } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }
}
