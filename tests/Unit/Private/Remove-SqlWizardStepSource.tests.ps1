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
Describe 'Remove-SqlWizardStepSource' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'source-remove.db')
        $script:cache = Join-Path -Path $TestDrive -ChildPath 'cache'
    }

    It 'Removes a source nothing was imported from' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $source = Add-SqlWizardStepSource -Context $Data.Admin -Name 'Unused' -Kind Folder -Location 'D:\Steps' -Confirm:$false
            Remove-SqlWizardStepSource -Context $Data.Admin -Id $source.Id -Confirm:$false
            Get-SqlWizardStepSource -Context $Data.Admin -Id $source.Id | Should -BeNullOrEmpty
        }
    }

    It 'Keeps a source an imported version came from, and the built-in source' {
        $modules = Join-Path -Path $TestDrive -ChildPath 'modules'
        $null = New-SqlWizardTestStepModule -Root $modules
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Modules = $modules; Cache = $script:cache } -ScriptBlock {
            param ($Data, $Modules, $Cache)
            $source = Add-SqlWizardStepSource -Context $Data.Admin -Name 'Used' -Kind Folder -Location $Modules -Confirm:$false
            $null = Import-SqlWizardStepModule -Context $Data.Admin -SourceId $source.Id -ModuleName 'SqlInstallSteps.Test' -Version '1.0.0' -CachePath $Cache -Confirm:$false
            { Remove-SqlWizardStepSource -Context $Data.Admin -Id $source.Id -Confirm:$false } | Should -Throw -ExpectedMessage '1 imported version(s) came from Used*'
            $null = Initialize-SqlWizardStepLibrary -DatabasePath $Data.DatabasePath -CachePath $Cache -Confirm:$false
            $builtIn = Get-SqlWizardStepSource -Context $Data.Admin | Where-Object -Property Kind -EQ 'BuiltIn'
            { Remove-SqlWizardStepSource -Context $Data.Admin -Id $builtIn.Id -Confirm:$false } | Should -Throw -ExpectedMessage 'The built-in source of the sample step cannot be removed.'
        }
    }
}