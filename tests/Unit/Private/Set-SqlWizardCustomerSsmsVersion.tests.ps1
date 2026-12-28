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
Describe 'Set-SqlWizardCustomerSsmsVersion' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'customer-ssms.db')
        $script:set = {
            param ([object]$Context, [string]$Version)
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $Context; Id = $script:data.ContosoId; Version = $Version } -ScriptBlock {
                param ($Context, $Id, $Version)
                Set-SqlWizardCustomerSsmsVersion -Context $Context -Id $Id -Version $Version -Confirm:$false
            }
        }
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Set-SqlWizardSoftwareRequirement -Context $Data.Admin -Name SSMS -Version '22.13.2' -Confirm:$false
        }
    }

    It 'Stores the customer''s own version with the user, and empty follows the global version again' {
        $own = & $script:set $script:data.Admin '22.14.0'

        $own.RequiredSsms | Should -BeExactly '22.14.0'
        $own.SsmsSource | Should -BeExactly 'Own'
        $own.SsmsChangedBy | Should -BeExactly 'admin'

        $global = & $script:set $script:data.Admin ''

        $global.RequiredSsms | Should -BeExactly '22.13.2'
        $global.SsmsSource | Should -BeExactly 'Global'
        $global.SsmsVersion | Should -BeNullOrEmpty
    }

    It 'Refuses another major version and a caller who may not edit, and changes nothing' {
        { & $script:set $script:data.Admin '21.2.1' } | Should -Throw -ExceptionType ([System.ArgumentException])
        { & $script:set $script:data.ContosoAdmin '22.14.0' } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])

        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            (Get-SqlWizardCustomerSoftware -Context $Data.Admin -CustomerId $Data.ContosoId -SkipArchives).SsmsSource
        } | Should -BeExactly 'Global'
    }
}
