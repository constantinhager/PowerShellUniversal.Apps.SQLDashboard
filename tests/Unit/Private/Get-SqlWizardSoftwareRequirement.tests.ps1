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
Describe 'Get-SqlWizardSoftwareRequirement' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'requirement-get.db')
    }

    It 'Returns nothing before an administrator sets a version' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            Get-SqlWizardSoftwareRequirement -Context $Data.ContosoAuthor -Name 'SSMS' | Should -BeNullOrEmpty
        }
    }

    It 'Returns the version with when and by whom it was set, to any caller' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Set-SqlWizardSoftwareRequirement -Context $Data.Admin -Name 'SSMS' -Version '22.13.2' -Confirm:$false

            $requirement = Get-SqlWizardSoftwareRequirement -Context $Data.ContosoAuthor
            $requirement.Version | Should -Be '22.13.2'
            $requirement.ChangedBy | Should -Be $Data.Admin.UserName
            $requirement.ChangedAt.Kind | Should -Be ([System.DateTimeKind]::Utc)
        }
    }
}
