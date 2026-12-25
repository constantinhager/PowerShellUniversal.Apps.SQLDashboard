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
Describe 'New-SqlWizardSigningKey' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'newkey.db')
        $script:signing = Initialize-SqlWizardTestSigningData -Data $script:data
    }

    It 'Creates a 32-byte key, hands it to the vault, and returns it once' {
        $result = InModuleScope -ModuleName $script:moduleName -Parameters @{ Signing = $script:signing } -ScriptBlock {
            param ($Signing)
            $stored = @{}
            $key = New-SqlWizardSigningKey -Context $Signing.ContosoAdmin -ProfileId $Signing.ProdId -StoreSecret { param ($Name, $Value) $stored[$Name] = $Value }.GetNewClosure() -Confirm:$false
            [pscustomobject]@{ Key = $key; Stored = $stored }
        }

        $result.Key.KeyId | Should -Match '^k-[0-9A-F]{6}$'
        $result.Key.SecretName | Should -BeExactly "SqlWizardSigningKey_$($result.Key.KeyId.Substring(2))"
        [Convert]::FromBase64String($result.Key.Secret).Length | Should -Be 32
        $result.Stored[$result.Key.SecretName] | Should -BeExactly $result.Key.Secret
        $result.Key.ProfileName | Should -BeExactly 'Environment Prod'
        ($result.Key.ExpiresAt - [datetime]::UtcNow).TotalDays | Should -BeGreaterThan 89.9
    }

    It 'Stores nothing when the vault fails' {
        $before = Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table SigningKey
        {
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Signing = $script:signing } -ScriptBlock {
                param ($Signing)
                New-SqlWizardSigningKey -Context $Signing.ContosoAdmin -ProfileId $Signing.ProdId -Rotate -StoreSecret { throw 'vault down' } -Confirm:$false
            }
        } | Should -Throw -ExpectedMessage '*vault down*'
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table SigningKey | Should -Be $before
        $statuses = InModuleScope -ModuleName $script:moduleName -Parameters @{ Signing = $script:signing } -ScriptBlock {
            param ($Signing)
            @((Get-SqlWizardSigningKey -Context $Signing.ContosoAdmin -ProfileId $Signing.ProdId).Status)
        }
        $statuses | Should -Not -Contain 'Retiring'
    }

    It 'Refuses a profile without the channel Manual, an Author, and another customer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Signing = $script:signing } -ScriptBlock {
            param ($Data, $Signing)
            { New-SqlWizardSigningKey -Context $Signing.ContosoAdmin -ProfileId $Signing.DevId -StoreSecret { } -Confirm:$false } | Should -Throw -ExpectedMessage '*does not set the channel Manual upload*'
            { New-SqlWizardSigningKey -Context $Data.ContosoAuthor -ProfileId $Signing.ProdId -StoreSecret { } -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
            { New-SqlWizardSigningKey -Context $Data.FabrikamAuthor -ProfileId $Signing.ProdId -StoreSecret { } -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }

    It 'Refuses to remove a profile while it has a key that is not revoked' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Signing = $script:signing } -ScriptBlock {
            param ($Signing)
            { Remove-SqlWizardProfile -Context $Signing.ContosoAdmin -Id $Signing.ProdId -Confirm:$false } | Should -Throw -ExpectedMessage '*signing key(s) that are not revoked*'
        }
    }
}
