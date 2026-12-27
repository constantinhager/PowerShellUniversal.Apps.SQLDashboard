BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The AD queries themselves are tested in Private\Test-SqlWizardDirectChannel.tests.ps1.
Describe 'Test-SqlWizardAppDirectChannel' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-direct-test.db')
        $script:signing = Initialize-SqlWizardTestSigningData -Data $script:data
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; ProdId = $script:signing.ProdId } -ScriptBlock {
            param ($Data, $ProdId)
            $null = Set-SqlWizardProfile -Context $Data.Admin -Id $ProdId -Settings @{ domain = 'contoso.com' } -Confirm:$false
        }
        Mock -ModuleName $script:moduleName -CommandName Test-SqlWizardDirectChannel -MockWith { [pscustomobject]@{ Success = $true; Identity = 'LAB\SQLLabPSU1$'; Checks = @([pscustomobject]@{ Label = 'The domain answers'; Passed = $true; Detail = "Domain $Domain" }) } }
    }

    AfterAll {
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
    }

    It 'Tests the domain of the profile setting for the customer''s Admin' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        $result = Test-SqlWizardAppDirectChannel -ProfileId $script:signing.ProdId

        $result.Success | Should -BeTrue
        Should -Invoke -ModuleName $script:moduleName -CommandName Test-SqlWizardDirectChannel -Times 1 -Exactly -ParameterFilter { $Domain -eq 'contoso.com' }
    }

    It 'Asks the PSU host''s own domain for a profile without the setting domain' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        $null = Test-SqlWizardAppDirectChannel -ProfileId $script:signing.DevId

        Should -Invoke -ModuleName $script:moduleName -CommandName Test-SqlWizardDirectChannel -Times 1 -Exactly -ParameterFilter { $Domain -eq '' }
    }

    It 'Refuses an Author and an unknown profile, and asks AD for neither' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')

        { Test-SqlWizardAppDirectChannel -ProfileId $script:signing.ProdId } | Should -Throw
        { Test-SqlWizardAppDirectChannel -ProfileId ([guid]::NewGuid().ToString()) } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        Should -Invoke -ModuleName $script:moduleName -CommandName Test-SqlWizardDirectChannel -Times 0 -Exactly
    }
}
