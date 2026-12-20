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
Describe 'Set-SqlWizardBaselineProfile' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'baseline-set.db')
    }

    It 'Replaces the settings, which every caller then reads' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Set-SqlWizardBaselineProfile -Context $Data.Admin -Settings @{ errorLogCount = 30; checkAllocationUnit = $true } -Confirm:$false
            $baseline = Set-SqlWizardBaselineProfile -Context $Data.Admin -Settings @{ errorLogCount = 40 } -Confirm:$false
            $baseline.Settings.Keys | Should -Be @('errorLogCount')
            $baseline.UpdatedBy | Should -Be 'admin'
            (Get-SqlWizardBaselineProfile -Context $Data.ContosoReader).Settings['errorLogCount'] | Should -Be 40
        }
    }

    It 'Feeds the baseline layer of the configuration merge' {
        $version = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'Baseline'
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; DefinitionId = $version.DefinitionId } -ScriptBlock {
            param ($Data, $DefinitionId)
            (Get-SqlWizardDefinitionLayer -Context $Data.ContosoAuthor -DefinitionId $DefinitionId).Baseline['errorLogCount'] | Should -Be 40
        }
    }

    It 'Refuses invalid settings and leaves the baseline unchanged' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { Set-SqlWizardBaselineProfile -Context $Data.Admin -Settings @{ errorLogCount = 3 } -Confirm:$false } | Should -Throw -ExceptionType ([System.ArgumentException]) -ExpectedMessage 'The baseline settings are not valid:*errorLogCount*'
            (Get-SqlWizardBaselineProfile -Context $Data.Admin).Settings['errorLogCount'] | Should -Be 40
        }
    }

    It 'Refuses a caller without the Administrator role' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { Set-SqlWizardBaselineProfile -Context $Data.ContosoAuthor -Settings @{} -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }
}