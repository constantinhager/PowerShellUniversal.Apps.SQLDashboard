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
Describe 'Set-SqlWizardCustomerSoftwareManagedBy' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'managed-by.db')
        $script:set = {
            param ([object]$Context, [string]$Id, [string]$ManagedBy)
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $Context; Id = $Id; ManagedBy = $ManagedBy } -ScriptBlock {
                param ($Context, $Id, $ManagedBy)
                Set-SqlWizardCustomerSoftwareManagedBy -Context $Context -Id $Id -ManagedBy $ManagedBy -Confirm:$false
            }
        }
    }

    It 'Switches to Customer and back and keeps the values' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Set-SqlWizardCustomerSsmsLayout -Context $Data.Admin -Id $Data.ContosoId -Path '\\fs1\media\SSMS' -Confirm:$false
        }

        (& $script:set $script:data.Admin $script:data.ContosoId 'Customer').SoftwareManagedBy | Should -BeExactly 'Customer'
        $back = & $script:set $script:data.Admin $script:data.ContosoId 'MSP'

        $back.SoftwareManagedBy | Should -BeExactly 'MSP'
        $back.SsmsLayoutPath | Should -BeExactly '\\fs1\media\SSMS'
    }

    It 'Refuses Customer for a customer without an Admin role' {
        { & $script:set $script:data.Admin $script:data.FabrikamId 'Customer' } | Should -Throw -ExpectedMessage 'Fabrikam has no Admin role, so nobody could change its software. Name an Admin group under Edit groups first.' -ExceptionType ([System.InvalidOperationException])
    }

    It 'Refuses everyone but a PSU Administrator' {
        { & $script:set $script:data.ContosoAdmin $script:data.ContosoId 'Customer' } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
    }
}
