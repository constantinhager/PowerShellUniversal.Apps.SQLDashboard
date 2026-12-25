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
Describe 'Get-SqlWizardStepReadme' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'readme.db')
        $script:cache = Join-Path -Path $TestDrive -ChildPath 'cache'
        $script:stepId = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Cache = $script:cache } -ScriptBlock {
            param ($Data, $Cache)
            $null = Initialize-SqlWizardStepLibrary -DatabasePath $Data.DatabasePath -CachePath $Cache -Confirm:$false
            $null = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId -RoleName 'Contoso-StepMaintainer' -Permission StepMaintainer -IdentityGroup 'LAB\Contoso-StepMaintainers'
            (Get-SqlWizardStepLibrary -Context $Data.Admin | Where-Object -Property Version -EQ '1.0.0').Steps[0].Id
        }
    }

    It 'Returns the README from the step cache for an administrator and a step maintainer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Cache = $script:cache; StepId = $script:stepId } -ScriptBlock {
            param ($Data, $Cache, $StepId)
            Get-SqlWizardStepReadme -Context $Data.Admin -StepVersionId $StepId -CachePath $Cache | Should -BeLike '# MarkerFile*'
            $maintainer = New-SqlWizardDataContext -UserName 'erin' -Role 'SqlWizard-User', 'Contoso-StepMaintainer' -DatabasePath $Data.DatabasePath
            Get-SqlWizardStepReadme -Context $maintainer -StepVersionId $StepId -CachePath $Cache | Should -BeLike '# MarkerFile*'
        }
    }

    It 'Returns an empty string when the step has no README' {
        Remove-Item -LiteralPath (Join-Path -Path $script:cache -ChildPath 'SqlInstallSteps.Sample\1.0.0\Steps\MarkerFile\README.md')
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Cache = $script:cache; StepId = $script:stepId } -ScriptBlock {
            param ($Data, $Cache, $StepId)
            Get-SqlWizardStepReadme -Context $Data.Admin -StepVersionId $StepId -CachePath $Cache | Should -Be ''
        }
    }

    It 'Refuses an author who maintains no steps, and an unknown step' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Cache = $script:cache; StepId = $script:stepId } -ScriptBlock {
            param ($Data, $Cache, $StepId)
            { Get-SqlWizardStepReadme -Context $Data.ContosoAuthor -StepVersionId $StepId -CachePath $Cache } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
            { Get-SqlWizardStepReadme -Context $Data.Admin -StepVersionId 'missing' -CachePath $Cache } | Should -Throw -ExpectedMessage 'The step version missing does not exist.'
        }
    }
}