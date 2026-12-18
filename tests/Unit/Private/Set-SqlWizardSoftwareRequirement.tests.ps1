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
Describe 'Set-SqlWizardSoftwareRequirement' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'requirement-set.db')
    }

    It 'Sets the version and replaces it later, keeping one row' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            (Set-SqlWizardSoftwareRequirement -Context $Data.Admin -Name 'SSMS' -Version ' 22.12.1 ' -Confirm:$false).Version | Should -Be '22.12.1'
            (Set-SqlWizardSoftwareRequirement -Context $Data.Admin -Name 'SSMS' -Version '22.13.2' -Confirm:$false).Version | Should -Be '22.13.2'
        }
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table SoftwareRequirement | Should -Be 1
    }

    It 'Refuses <Case>' -ForEach @(
        @{ Case = 'a text that is no version'; Version = 'latest'; Message = "*'latest' is not a version*" }
        @{ Case = 'another major version than the package installs'; Version = '21.6.17'; Message = '*installs SSMS 22*' }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Version = $Version; Message = $Message } -ScriptBlock {
            param ($Data, $Version, $Message)
            { Set-SqlWizardSoftwareRequirement -Context $Data.Admin -Name 'SSMS' -Version $Version -Confirm:$false } | Should -Throw -ExceptionType ([System.ArgumentException]) -ExpectedMessage $Message
        }
    }

    It 'Refuses a caller without the Administrator role' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { Set-SqlWizardSoftwareRequirement -Context $Data.ContosoAuthor -Name 'SSMS' -Version '22.13.2' -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }
}
