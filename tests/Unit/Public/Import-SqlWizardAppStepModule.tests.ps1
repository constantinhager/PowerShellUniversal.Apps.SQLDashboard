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
Describe 'Import-SqlWizardAppStepModule' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:originalCache = Get-PSFConfigValue -FullName 'SqlInstallWizard.Step.CachePath'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-steps.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
        Set-PSFConfig -FullName 'SqlInstallWizard.Step.CachePath' -Value (Join-Path -Path $TestDrive -ChildPath 'cache')
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Initialize-SqlWizardStepLibrary -DatabasePath $Data.DatabasePath -Confirm:$false
            $null = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId -RoleName 'Contoso-StepMaintainer' -Permission StepMaintainer -IdentityGroup 'LAB\Contoso-StepMaintainers'
        }
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
        if ($script:originalCache) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Step.CachePath' -Value $script:originalCache
        }
    }
    It 'Imports a valid version and refuses a broken one with its reasons' {
        $modules = Join-Path -Path $TestDrive -ChildPath 'modules'
        $null = New-SqlWizardTestStepModule -Root $modules
        $null = New-SqlWizardTestStepModule -Root $modules -ModuleName 'SqlInstallSteps.Broken' -ManifestOverride @{ First = @{ Idempotent = '$false' } }
        $User = 'admin'
        $Roles = @('Administrator')
        $source = Add-SqlWizardAppStepSource -Name 'Folder' -Kind Folder -Location $modules -Confirm:$false

        (Import-SqlWizardAppStepModule -SourceId $source.Id -ModuleName 'SqlInstallSteps.Test' -Version '1.0.0' -Confirm:$false).Status | Should -Be 'Imported'
        $refused = Import-SqlWizardAppStepModule -SourceId $source.Id -ModuleName 'SqlInstallSteps.Broken' -Version '1.0.0' -Confirm:$false
        $refused.Status | Should -Be 'Refused'
        $refused.Reasons | Should -Contain 'First: Idempotent is $false: a step must be safe to run again, so the library refuses it.'
    }
}