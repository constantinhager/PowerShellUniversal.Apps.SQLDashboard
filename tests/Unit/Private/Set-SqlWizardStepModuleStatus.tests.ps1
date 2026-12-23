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
Describe 'Set-SqlWizardStepModuleStatus' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'module-status.db')
        $script:ids = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Initialize-SqlWizardStepLibrary -DatabasePath $Data.DatabasePath -CachePath (Join-Path -Path $TestDrive -ChildPath 'cache') -Confirm:$false
            $module = Get-SqlWizardStepLibrary -Context $Data.Admin
            @{ Module = $module.Id; Step = $module.Steps[0].Id }
        }
    }

    It 'Refuses to retire a version the latest version of a definition uses, and names it' {
        $version = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'Uses-Sample'
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids; VersionId = $version.Id } -ScriptBlock {
            param ($Data, $Ids, $VersionId)
            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'INSERT INTO StepSelection (DefinitionVersionId, StepVersionId, Hash) SELECT $VersionId, Id, Hash FROM StepVersion WHERE Id = $StepId;' -Parameter @{ VersionId = $VersionId; StepId = $Ids.Step }
                { Set-SqlWizardStepModuleStatus -Context $Data.Admin -ModuleVersionId $Ids.Module -Status Retired -Confirm:$false } | Should -Throw -ExpectedMessage 'SqlInstallSteps.Sample 1.0.0 is used by Contoso/Uses-Sample*'
                $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'DELETE FROM StepSelection;'
            }
            finally {
                $connection.Dispose()
            }
        }
    }

    It 'Retires an unused version and takes it back to Deprecated' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            (Set-SqlWizardStepModuleStatus -Context $Data.Admin -ModuleVersionId $Ids.Module -Status Retired -Confirm:$false).Status | Should -Be 'Retired'
            { Set-SqlWizardCustomerStep -Context $Data.Admin -CustomerId $Data.ContosoId -StepVersionId $Ids.Step -State Enabled -Confirm:$false } | Should -Throw -ExpectedMessage '*retired in the library*'
            (Set-SqlWizardStepModuleStatus -Context $Data.Admin -ModuleVersionId $Ids.Module -Status Deprecated -Confirm:$false).Status | Should -Be 'Deprecated'
            { Set-SqlWizardStepModuleStatus -Context $Data.Admin -ModuleVersionId $Ids.Module -Status Deprecated -Confirm:$false } | Should -Throw -ExpectedMessage '*is not retired.'
        }
    }

    It 'Refuses a caller without the Administrator role' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            { Set-SqlWizardStepModuleStatus -Context $Data.ContosoAuthor -ModuleVersionId $Ids.Module -Status Retired -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }
}