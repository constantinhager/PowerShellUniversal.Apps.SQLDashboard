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
Describe 'Get-SqlWizardSigningKey' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'keys.db')
        $script:signing = Initialize-SqlWizardTestSigningData -Data $script:data
        $script:keys = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Signing = $script:signing } -ScriptBlock {
            param ($Data, $Signing)
            $old = New-SqlWizardSigningKey -Context $Signing.ContosoAdmin -ProfileId $Signing.ProdId -StoreSecret { } -Confirm:$false
            $new = New-SqlWizardSigningKey -Context $Signing.ContosoAdmin -ProfileId $Signing.ProdId -Rotate -StoreSecret { } -Confirm:$false
            [pscustomobject]@{ Old = $old; New = $new }
        }
    }

    It 'Lists the keys of a profile newest first with their status and never the key' {
        $keys = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Signing = $script:signing } -ScriptBlock {
            param ($Data, $Signing)
            Get-SqlWizardSigningKey -Context $Data.ContosoReader -ProfileId $Signing.ProdId
        }

        @($keys.KeyId) | Should -Be @($script:keys.New.KeyId, $script:keys.Old.KeyId)
        $keys[0].Status | Should -BeExactly 'Active'
        $keys[0].DaysLeft | Should -Be 90
        $keys[0].CreatedBy | Should -BeExactly 'erin'
        $keys[1].Status | Should -BeExactly 'Retiring'
        $keys[1].DaysLeft | Should -Be 7
        $keys[0].PSObject.Properties.Name | Should -Not -Contain 'Secret'
    }

    It 'Expires a retiring key after 7 days and warns 14 days before the expiry' {
        $later = InModuleScope -ModuleName $script:moduleName -Parameters @{ Signing = $script:signing } -ScriptBlock {
            param ($Signing)
            Get-SqlWizardSigningKey -Context $Signing.ContosoAdmin -ProfileId $Signing.ProdId -Now ([datetime]::UtcNow.AddDays(80))
        }
        $later[1].Status | Should -BeExactly 'Expired'
        $later[0].DaysLeft | Should -Be 10
        $later[0].Warning | Should -BeTrue

        $warnings = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Signing = $script:signing } -ScriptBlock {
            param ($Data, $Signing)
            [pscustomobject]@{
                Admin   = @(Get-SqlWizardSigningKey -Context $Signing.ContosoAdmin -Now ([datetime]::UtcNow.AddDays(80)))
                Author  = @(Get-SqlWizardSigningKey -Context $Data.ContosoAuthor -Now ([datetime]::UtcNow.AddDays(80)))
                Earlier = @(Get-SqlWizardSigningKey -Context $Data.Admin -Now ([datetime]::UtcNow.AddDays(70)))
            }
        }
        @($warnings.Admin.KeyId) | Should -Be @($script:keys.New.KeyId)
        $warnings.Admin[0].CustomerName | Should -BeExactly 'Contoso'
        $warnings.Author.Count | Should -Be 0
        $warnings.Earlier.Count | Should -Be 0
    }

    It 'Shows nothing of another customer' {
        $keys = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Signing = $script:signing } -ScriptBlock {
            param ($Data, $Signing)
            @(Get-SqlWizardSigningKey -Context $Data.FabrikamAuthor -ProfileId $Signing.ProdId)
        }
        $keys.Count | Should -Be 0
    }
}
