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
Describe 'Set-SqlWizardAppCustomerStep' -Tag 'Unit' -Skip:(-not $IsWindows) {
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
    It 'Lets a step maintainer enable a step for the customer only' {
        $User = 'admin'
        $Roles = @('Administrator')
        $stepId = (Get-SqlWizardAppStepLibrary).Steps[0].Id
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-StepMaintainer')
        $step = Set-SqlWizardAppCustomerStep -CustomerId $script:data.ContosoId -StepVersionId $stepId -State Enabled -Confirm:$false
        $step.State | Should -Be 'Enabled'
        $step.StateChangedBy | Should -Be 'erin'
        { Set-SqlWizardAppCustomerStep -CustomerId $script:data.FabrikamId -StepVersionId $stepId -State Enabled -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
    }

    It 'Refuses an author of the customer' {
        $User = 'admin'
        $Roles = @('Administrator')
        $stepId = (Get-SqlWizardAppStepLibrary).Steps[0].Id
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        { Set-SqlWizardAppCustomerStep -CustomerId $script:data.ContosoId -StepVersionId $stepId -State Off -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
    }
}