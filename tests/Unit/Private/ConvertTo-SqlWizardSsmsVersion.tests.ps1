BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'ConvertTo-SqlWizardSsmsVersion' -Tag 'Unit' {
    It 'Returns <Version> trimmed' -ForEach @(
        @{ Version = ' 22.13.2 '; Expected = '22.13.2' }
        @{ Version = '22.14'; Expected = '22.14' }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Version = $Version } -ScriptBlock {
            param ($Version)
            ConvertTo-SqlWizardSsmsVersion -Version $Version
        } | Should -BeExactly $Expected
    }

    It 'Refuses <Version>' -ForEach @(
        @{ Version = 'latest'; Message = '*is not a version such as 22.13.2.' }
        @{ Version = ''; Message = '*is not a version such as 22.13.2.' }
        @{ Version = '21.2.1'; Message = 'The package installs SSMS 22; 21.2.1 is another major version.' }
    ) {
        {
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Version = $Version } -ScriptBlock {
                param ($Version)
                ConvertTo-SqlWizardSsmsVersion -Version $Version
            }
        } | Should -Throw -ExpectedMessage $Message -ExceptionType ([System.ArgumentException])
    }
}
