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
Describe 'Get-SqlWizardStepSource' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'source-get.db')
    }

    It 'Lists the sources and resolves the folder of the built-in source' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $folder = Add-SqlWizardStepSource -Context $Data.Admin -Name 'Team share' -Kind Folder -Location 'D:\StepModules' -Confirm:$false
            $null = Initialize-SqlWizardStepLibrary -DatabasePath $Data.DatabasePath -CachePath (Join-Path -Path $TestDrive -ChildPath 'cache') -Confirm:$false
            $sources = @(Get-SqlWizardStepSource -Context $Data.Admin)
            $sources.Name | Should -Be @('Team share', 'Sample steps')
            $sources[1].Path | Should -BeLike '*\Data\SampleSteps'
            $sources[1].ImportedVersions | Should -Be 1
            (Get-SqlWizardStepSource -Context $Data.Admin -Id $folder.Id).Path | Should -Be 'D:\StepModules'
        }
    }

    It 'Refuses a caller without the Administrator role' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { Get-SqlWizardStepSource -Context $Data.ContosoAuthor } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }
}