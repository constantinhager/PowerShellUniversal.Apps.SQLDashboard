BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The direct check itself is tested in Private\Invoke-SqlWizardDirectVerification.tests.ps1.
Describe 'Invoke-SqlWizardAppVerification and Get-SqlWizardAppVerification' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-verification.db')
        $script:signing = Initialize-SqlWizardTestSigningData -Data $script:data
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; DevId = $script:signing.DevId } -ScriptBlock {
            param ($Data, $DevId)
            $null = Set-SqlWizardProfile -Context $Data.Admin -Id $DevId -VerificationChannel Direct -Confirm:$false
        }
        $script:direct = New-SqlWizardTestDefinitionVersion -Context $script:data.Admin -CustomerId $script:data.ContosoId -Name 'SQL-DIRECT' -ProfileId $script:signing.DevId
        $script:manual = New-SqlWizardTestDefinitionVersion -Context $script:data.Admin -CustomerId $script:data.ContosoId -Name 'SQL-MANUAL' -ProfileId $script:signing.ProdId
        Mock -ModuleName $script:moduleName -CommandName Invoke-SqlWizardDirectVerification -MockWith { [pscustomobject]@{ Checked = 2; Changed = 1; Errors = [string[]]@(); Results = @() } }
    }

    AfterAll {
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
    }

    It 'Runs the direct check for a definition with the channel Direct as the signed-in user' {
        $User = 'bob'
        $Roles = @('SqlWizard-User', 'Contoso-Reader')

        $result = Invoke-SqlWizardAppVerification -DefinitionId $script:direct.DefinitionId

        $result.Channel | Should -BeExactly 'Direct'
        $result.Checked | Should -Be 2
        Should -Invoke -ModuleName $script:moduleName -CommandName Invoke-SqlWizardDirectVerification -Times 1 -Exactly -ParameterFilter { $DefinitionId -eq $script:direct.DefinitionId -and $Trigger -eq 'User' -and $Context.UserName -eq 'bob' }
        (Get-SqlWizardAppVerification -DefinitionId $script:direct.DefinitionId).ProfileName | Should -BeExactly 'Environment Dev'
    }

    It 'Checks nothing for Manual upload' {
        $User = 'bob'
        $Roles = @('SqlWizard-User', 'Contoso-Reader')

        $result = Invoke-SqlWizardAppVerification -DefinitionId $script:manual.DefinitionId

        $result.Channel | Should -BeExactly 'Manual'
        $result.Checked | Should -Be 0
        Should -Invoke -ModuleName $script:moduleName -CommandName Invoke-SqlWizardDirectVerification -Times 0 -Exactly -ParameterFilter { $DefinitionId -eq $script:manual.DefinitionId }
    }
}
