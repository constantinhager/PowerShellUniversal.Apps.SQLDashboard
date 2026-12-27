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
Describe 'Revoke-SqlWizardSigningKey' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'revoke.db')
        $script:signing = Initialize-SqlWizardTestSigningData -Data $script:data
        $script:key = InModuleScope -ModuleName $script:moduleName -Parameters @{ Signing = $script:signing } -ScriptBlock {
            param ($Signing)
            New-SqlWizardSigningKey -Context $Signing.ContosoAdmin -ProfileId $Signing.ProdId -StoreSecret { } -Confirm:$false
        }
    }

    It 'Refuses an Author and an unknown key' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; KeyId = $script:key.KeyId } -ScriptBlock {
            param ($Data, $KeyId)
            { Revoke-SqlWizardSigningKey -Context $Data.ContosoAuthor -KeyId $KeyId -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
            { Revoke-SqlWizardSigningKey -Context $Data.Admin -KeyId 'k-000000' -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }

    It 'Ends the acceptance at once, records who revoked it, and lets the profile go' {
        $result = InModuleScope -ModuleName $script:moduleName -Parameters @{ Signing = $script:signing; KeyId = $script:key.KeyId } -ScriptBlock {
            param ($Signing, $KeyId)
            $revoked = Revoke-SqlWizardSigningKey -Context $Signing.ContosoAdmin -KeyId $KeyId -Confirm:$false
            $again = try { Revoke-SqlWizardSigningKey -Context $Signing.ContosoAdmin -KeyId $KeyId -Confirm:$false; '' } catch { $_.Exception.Message }
            Remove-SqlWizardProfile -Context $Signing.ContosoAdmin -Id $Signing.ProdId -Confirm:$false
            [pscustomobject]@{ Revoked = $revoked; Again = $again }
        }

        $result.Revoked.Status | Should -BeExactly 'Revoked'
        $result.Revoked.Accepted | Should -BeFalse
        $result.Revoked.RevokedBy | Should -BeExactly 'erin'
        $result.Revoked.SecretName | Should -BeExactly "SqlWizardSigningKey_$($script:key.KeyId.Substring(2))"
        $result.Again | Should -BeLike '*revoked already*'
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table SigningKey | Should -Be 0
    }
}
