BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The values and the editor rule are tested in Private\Get-SqlWizardCustomerSoftware.tests.ps1.
Describe 'Get-SqlWizardAppCustomerSoftware' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:originalTools = Get-PSFConfigValue -FullName 'SqlInstallWizard.ToolArchive.Path'
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-customer-software.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
        Set-PSFConfig -FullName 'SqlInstallWizard.ToolArchive.Path' -Value (Join-Path -Path $TestDrive -ChildPath 'tools')
    }

    AfterAll {
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        Set-PSFConfig -FullName 'SqlInstallWizard.ToolArchive.Path' -Value $script:originalTools
    }

    It 'Returns the customers of the signed-in user with the inventory counts' {
        Mock -ModuleName $script:moduleName -CommandName Get-SqlWizardNodeInventory -MockWith {
            [pscustomobject]@{ CustomerId = $CustomerId; SsmsFlag = 'Current'; NeedsAttention = $false }
            [pscustomobject]@{ CustomerId = $CustomerId; SsmsFlag = 'Older'; NeedsAttention = $true }
            [pscustomobject]@{ CustomerId = $CustomerId; SsmsFlag = 'Current'; NeedsAttention = $true }
        }
        $User = 'bob'
        $Roles = @('SqlWizard-User', 'Contoso-Reader')

        $software = @(Get-SqlWizardAppCustomerSoftware -CustomerId $script:data.ContosoId -IncludeInventory)

        $software.Count | Should -Be 1
        $software[0].CustomerName | Should -BeExactly 'Contoso'
        $software[0].CanEdit | Should -BeFalse
        $software[0].Archives.Count | Should -Be 3
        $software[0].Inventory.Total | Should -Be 3
        $software[0].Inventory.Current | Should -Be 1
        $software[0].Inventory.NeedsAttention | Should -Be 2
    }

    It 'Returns nothing for a customer of another customer''s author' {
        $User = 'carol'
        $Roles = @('SqlWizard-User', 'Fabrikam-Author')

        Get-SqlWizardAppCustomerSoftware -CustomerId $script:data.ContosoId | Should -BeNullOrEmpty
        @(Get-SqlWizardAppCustomerSoftware -SkipArchives).CustomerName | Should -Be @('Fabrikam')
    }
}
