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
Describe 'Set-SqlWizardCustomerStep' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'customer-step.db')
        $script:stepId = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Initialize-SqlWizardStepLibrary -DatabasePath $Data.DatabasePath -CachePath (Join-Path -Path $TestDrive -ChildPath 'cache') -Confirm:$false
            (Get-SqlWizardStepLibrary -Context $Data.Admin).Steps[0].Id
        }
    }

    It 'Enables a step for one customer only and records who did it' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; StepId = $script:stepId } -ScriptBlock {
            param ($Data, $StepId)
            $step = Set-SqlWizardCustomerStep -Context $Data.Admin -CustomerId $Data.ContosoId -StepVersionId $StepId -State Enabled -Confirm:$false
            $step.State | Should -Be 'Enabled'
            $step.StateChangedBy | Should -Be 'admin'
            (Get-SqlWizardStepLibrary -Context $Data.FabrikamAuthor -CustomerId $Data.FabrikamId).Steps[0].State | Should -Be 'Off'
        }
    }

    It 'Deprecates and turns off a step no definition uses' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; StepId = $script:stepId } -ScriptBlock {
            param ($Data, $StepId)
            (Set-SqlWizardCustomerStep -Context $Data.Admin -CustomerId $Data.ContosoId -StepVersionId $StepId -State Deprecated -Confirm:$false).State | Should -Be 'Deprecated'
            (Set-SqlWizardCustomerStep -Context $Data.Admin -CustomerId $Data.ContosoId -StepVersionId $StepId -State Off -Confirm:$false).State | Should -Be 'Off'
        }
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table 'CustomerStep' | Should -Be 0
    }

    It 'Refuses to retire a step the latest version of a definition uses, and names the definition' {
        $version = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'Uses-Step'
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; StepId = $script:stepId; VersionId = $version.Id } -ScriptBlock {
            param ($Data, $StepId, $VersionId)
            $null = Set-SqlWizardCustomerStep -Context $Data.Admin -CustomerId $Data.ContosoId -StepVersionId $StepId -State Enabled -Confirm:$false
            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'INSERT INTO StepSelection (DefinitionVersionId, StepVersionId, Hash) SELECT $VersionId, Id, Hash FROM StepVersion WHERE Id = $StepId;' -Parameter @{ VersionId = $VersionId; StepId = $StepId }
            }
            finally {
                $connection.Dispose()
            }
            { Set-SqlWizardCustomerStep -Context $Data.Admin -CustomerId $Data.ContosoId -StepVersionId $StepId -State Retired -Confirm:$false } | Should -Throw -ExpectedMessage 'MarkerFile is used by Uses-Step; deprecate it instead*'
            (Set-SqlWizardCustomerStep -Context $Data.Admin -CustomerId $Data.ContosoId -StepVersionId $StepId -State Deprecated -Confirm:$false).State | Should -Be 'Deprecated'
        }
    }

    It 'Refuses a caller without the Administrator role and a step that does not exist' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; StepId = $script:stepId } -ScriptBlock {
            param ($Data, $StepId)
            { Set-SqlWizardCustomerStep -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -StepVersionId $StepId -State Enabled -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
            { Set-SqlWizardCustomerStep -Context $Data.Admin -CustomerId $Data.ContosoId -StepVersionId 'missing' -State Enabled -Confirm:$false } | Should -Throw -ExpectedMessage 'The step version missing does not exist.'
        }
    }

    It 'Lets a step maintainer of the customer change the state, and shows who uses the step and where it is on' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; StepId = $script:stepId } -ScriptBlock {
            param ($Data, $StepId)
            $null = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.FabrikamId -RoleName 'Fabrikam-StepMaintainer' -Permission StepMaintainer -IdentityGroup 'LAB\Fabrikam-StepMaintainers'
            $maintainer = New-SqlWizardDataContext -UserName 'frank' -Role 'SqlWizard-User', 'Fabrikam-StepMaintainer' -DatabasePath $Data.DatabasePath
            (Set-SqlWizardCustomerStep -Context $maintainer -CustomerId $Data.FabrikamId -StepVersionId $StepId -State Enabled -Confirm:$false).StateChangedBy | Should -Be 'frank'
            { Set-SqlWizardCustomerStep -Context $maintainer -CustomerId $Data.ContosoId -StepVersionId $StepId -State Enabled -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
            (Get-SqlWizardStepLibrary -Context $Data.Admin).Steps[0].EnabledFor | Should -Be @('Contoso', 'Fabrikam')
            (Get-SqlWizardStepLibrary -Context $Data.Admin -CustomerId $Data.ContosoId).Steps[0].UsedBy | Should -Be @('Uses-Step')
            { Get-SqlWizardStepLibrary -Context $maintainer -CustomerId $Data.ContosoId } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }
}
