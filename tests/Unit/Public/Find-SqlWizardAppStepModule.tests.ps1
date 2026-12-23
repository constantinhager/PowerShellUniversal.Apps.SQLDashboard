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
Describe 'Find-SqlWizardAppStepModule' -Tag 'Unit' -Skip:(-not $IsWindows) {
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
    It 'Lists the versions of a source with their library status' {
        $User = 'admin'
        $Roles = @('Administrator')
        $offer = Find-SqlWizardAppStepModule -SourceId (Get-SqlWizardAppStepSource).Id
        @($offer.ModuleName | Sort-Object -Unique) | Should -Be @('SqlInstallSteps.Sample')
        @($offer.Version | Sort-Object) | Should -Be @('1.0.0', '1.0.1')
        ($offer | Where-Object -Property Version -EQ '1.0.1').Status | Should -Be 'Imported'
        ($offer | Where-Object -Property Version -EQ '1.0.0').Status | Should -Be 'Deprecated' -Because 'importing a newer version deprecates the older one'
    }
}