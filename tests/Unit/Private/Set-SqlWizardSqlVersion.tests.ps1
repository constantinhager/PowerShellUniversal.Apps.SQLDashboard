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
Describe 'Set-SqlWizardSqlVersion' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'sqlversion.db')
    }

    It 'Adds a version that step 2 then offers' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $version = Set-SqlWizardSqlVersion -Context $Data.Admin -Version '2028' -Name 'SQL Server 2028' -ExtendedEnd '2039-01-11' -DbatoolsSupported $true -Confirm:$false

            $version.Name | Should -Be 'SQL Server 2028'
            $version.ExtendedEnd | Should -Be ([datetime]'2039-01-11')
            $version.DbatoolsSupported | Should -BeTrue
            (Get-SqlWizardSqlVersion -Context $Data.ContosoAuthor -AsOf '2027-01-01').Version | Should -Contain '2028'
        }
    }

    It 'Changes an existing version, and turning dbatools support off hides it' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $version = Set-SqlWizardSqlVersion -Context $Data.Admin -Version '2017' -Name 'SQL Server 2017' -ExtendedEnd '2027-10-12' -DbatoolsSupported $false -Confirm:$false

            $version.IsAvailable | Should -BeFalse
            (Get-SqlWizardSqlVersion -Context $Data.ContosoAuthor -AsOf '2027-01-01').Version | Should -Not -Contain '2017'
        }
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table SqlVersion | Should -Be 5
    }

    It 'Refuses a caller without the Administrator role' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { Set-SqlWizardSqlVersion -Context $Data.ContosoAuthor -Version '2029' -Name 'SQL Server 2029' -ExtendedEnd '2040-01-01' -DbatoolsSupported $true -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }
}
