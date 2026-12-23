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
Describe 'Get-SqlWizardAppStepLibrary' -Tag 'Unit' -Skip:(-not $IsWindows) {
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
    It 'Returns the library to an administrator and the customer state to a step maintainer' {
        $User = 'admin'
        $Roles = @('Administrator')
        @((Get-SqlWizardAppStepLibrary).ModuleName | Sort-Object -Unique) | Should -Be @('SqlInstallSteps.Sample')
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-StepMaintainer')
        (Get-SqlWizardAppStepLibrary -CustomerId $script:data.ContosoId).Steps[0].State | Should -Be 'Off'
        { Get-SqlWizardAppStepLibrary } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
    }
}