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
Describe 'Find-SqlWizardStepModule' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'find.db')
        $script:modules = Join-Path -Path $TestDrive -ChildPath 'modules'
        $null = New-SqlWizardTestStepModule -Root $script:modules -Version '1.0.0'
        $null = New-SqlWizardTestStepModule -Root $script:modules -Version '1.1.0'
        $null = New-Item -Path (Join-Path -Path $script:modules -ChildPath 'NotSteps\1.0.0') -ItemType Directory -Force
    }

    It 'Lists the versions of a folder newest first and marks the imported one' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Modules = $script:modules } -ScriptBlock {
            param ($Data, $Modules)
            $source = Add-SqlWizardStepSource -Context $Data.Admin -Name 'Folder' -Kind Folder -Location $Modules -Confirm:$false
            $null = Import-SqlWizardStepModule -Context $Data.Admin -SourceId $source.Id -ModuleName 'SqlInstallSteps.Test' -Version '1.0.0' -CachePath (Join-Path -Path $TestDrive -ChildPath 'cache') -Confirm:$false
            $offers = @(Find-SqlWizardStepModule -Context $Data.Admin -SourceId $source.Id)
            $offers.Version | Should -Be @('1.1.0', '1.0.0')
            $offers.IsImported | Should -Be @($false, $true)
            $offers[1].Status | Should -Be 'Imported'
        }
    }

    It 'Lists the stable versions of a repository' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            Mock -CommandName Find-PSResource -ParameterFilter { $Name -eq 'SqlInstallSteps.*' } -MockWith { [pscustomobject]@{ Name = 'SqlInstallSteps.Lab'; Version = [version]'1.0.0'; Prerelease = '' } }
            Mock -CommandName Find-PSResource -ParameterFilter { $Name -eq 'SqlInstallSteps.Lab' } -MockWith {
                [pscustomobject]@{ Name = 'SqlInstallSteps.Lab'; Version = [version]'1.0.0'; Prerelease = '' }
                [pscustomobject]@{ Name = 'SqlInstallSteps.Lab'; Version = [version]'1.1.0'; Prerelease = 'preview1' }
            }
            $source = Add-SqlWizardStepSource -Context $Data.Admin -Name 'Feed' -Kind Repository -Location 'SqlWizardFeed' -Confirm:$false
            $offers = @(Find-SqlWizardStepModule -Context $Data.Admin -SourceId $source.Id)
            $offers.ModuleName | Should -Be @('SqlInstallSteps.Lab')
            $offers.Version | Should -Be @('1.0.0')
            Should -Invoke -CommandName Find-PSResource -ParameterFilter { $Repository -eq 'SqlWizardFeed' } -Times 2 -Exactly
        }
    }

    It 'Refuses a source that does not exist' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { Find-SqlWizardStepModule -Context $Data.Admin -SourceId 'missing' } | Should -Throw -ExpectedMessage 'The step source missing does not exist.'
        }
    }
}