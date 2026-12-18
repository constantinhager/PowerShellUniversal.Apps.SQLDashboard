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
Describe 'Set-SqlWizardCustomerSsmsLayout' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'ssms-layout.db')
    }

    It 'Sets the share without a trailing backslash, which the customer''s author then reads' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            (Set-SqlWizardCustomerSsmsLayout -Context $Data.Admin -Id $Data.ContosoId -Path ' \\fs\media\SSMS\ ' -Confirm:$false).SsmsLayoutPath | Should -Be '\\fs\media\SSMS'
            (Get-SqlWizardCustomer -Context $Data.ContosoAuthor -Id $Data.ContosoId).SsmsLayoutPath | Should -Be '\\fs\media\SSMS'
        }
    }

    It 'Clears the share with an empty path' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            (Set-SqlWizardCustomerSsmsLayout -Context $Data.Admin -Id $Data.ContosoId -Path '' -Confirm:$false).SsmsLayoutPath | Should -BeNullOrEmpty
        }
    }

    It 'Refuses a local path' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { Set-SqlWizardCustomerSsmsLayout -Context $Data.Admin -Id $Data.ContosoId -Path 'D:\SSMS' -Confirm:$false } | Should -Throw -ExceptionType ([System.ArgumentException]) -ExpectedMessage 'SSMS layout share:*'
        }
    }

    It 'Refuses a caller without the Administrator role' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { Set-SqlWizardCustomerSsmsLayout -Context $Data.ContosoAuthor -Id $Data.ContosoId -Path '\\fs\media\SSMS' -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }
}
