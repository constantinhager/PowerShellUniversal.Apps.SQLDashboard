BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    # PowerShell Universal is not installed on build agents; stub its variable commands so they can be mocked.
    $script:stubbedCommands = foreach ($commandName in 'New-PSUVariable', 'Get-PSUVariable', 'Remove-PSUVariable', 'Get-PSUSecretVault') {
        if (-not (Get-Command -Name $commandName -ErrorAction SilentlyContinue)) {
            $null = New-Item -Path "Function:\global:$commandName" -Value {
                [CmdletBinding(SupportsShouldProcess)]
                param ($Name, $Value, $Vault, $Description, [switch]$ValueOnly, $Variable, [switch]$RemoveSecret)
                throw 'Not mocked.'
            }
            $commandName
        }
    }
}

AfterAll {
    foreach ($commandName in $script:stubbedCommands) {
        Remove-Item -Path "Function:\global:$commandName" -ErrorAction SilentlyContinue
    }
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Signing key secrets in the PSU vault' -Tag 'Unit' {
    BeforeEach {
        $script:vault = @{}
        Mock -ModuleName $script:moduleName -CommandName New-PSUVariable -MockWith { $script:vault[$Name] = [pscustomobject]@{ Id = 7; Name = $Name; Value = $Value; Vault = $Vault } }
        Mock -ModuleName $script:moduleName -CommandName Get-PSUVariable -MockWith {
            $variable = $script:vault[$Name]
            if ($variable -and $ValueOnly) { $variable.Value } else { $variable }
        }
        Mock -ModuleName $script:moduleName -CommandName Remove-PSUVariable -MockWith { $script:vault.Remove($Variable.Name) }
    }

    It 'Set-SqlWizardSigningSecret stores the key in the configured vault and reads it back' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            Set-SqlWizardSigningSecret -Name 'SqlWizardSigningKey_7C2E91' -Value 'c2VjcmV0'
            Get-SqlWizardSigningSecret -Name 'SqlWizardSigningKey_7C2E91' | Should -BeExactly 'c2VjcmV0'
        }
        $script:vault['SqlWizardSigningKey_7C2E91'].Vault | Should -BeExactly 'Database'
    }

    It 'Set-SqlWizardSigningSecret removes the secret and fails when the vault returns another value' {
        Mock -ModuleName $script:moduleName -CommandName Get-PSUVariable -MockWith { if ($ValueOnly) { 'other' } else { $script:vault[$Name] } }
        { InModuleScope -ModuleName $script:moduleName -ScriptBlock { Set-SqlWizardSigningSecret -Name 'SqlWizardSigningKey_7C2E91' -Value 'c2VjcmV0' } } | Should -Throw -ExpectedMessage '*did not return the stored signing key*'
        $script:vault.ContainsKey('SqlWizardSigningKey_7C2E91') | Should -BeFalse
    }

    It 'Names for each vault PSU offers which way of reading returned the stored value' {
        Mock -ModuleName $script:moduleName -CommandName Get-PSUSecretVault -MockWith { [pscustomobject]@{ Name = 'Database' }, [pscustomobject]@{ Name = 'PowerShell Secret Store' } }
        Mock -ModuleName $script:moduleName -CommandName Get-PSUVariable -MockWith {
            $variable = $script:vault[$Name]
            if ($variable -and $ValueOnly) { if ($variable.Vault -eq 'PowerShell Secret Store') { $variable.Value } } else { $variable }
        }

        $failure = { InModuleScope -ModuleName $script:moduleName -ScriptBlock { Set-SqlWizardSigningSecret -Name 'SqlWizardSigningKey_7C2E91' -Value 'c2VjcmV0' -Confirm:$false } } | Should -Throw -PassThru

        $failure.Exception.Message | Should -BeLike '*Database: *Get-PSUVariable: nothing*'
        $failure.Exception.Message | Should -BeLike '*PowerShell Secret Store: *Get-PSUVariable: a String, the stored value*'
        $failure.Exception.Message | Should -Not -BeLike '*c2VjcmV0*'
        $script:vault.Count | Should -Be 0
    }

    It 'Get-SqlWizardSigningSecret turns a credential into its plain text' {
        Mock -ModuleName $script:moduleName -CommandName Get-PSUVariable -MockWith { [pscredential]::new('key', (ConvertTo-SecureString -String 'c2VjcmV0' -AsPlainText -Force)) }
        InModuleScope -ModuleName $script:moduleName -ScriptBlock { Get-SqlWizardSigningSecret -Name 'SqlWizardSigningKey_7C2E91' } | Should -BeExactly 'c2VjcmV0'
    }

    It 'Remove-SqlWizardSigningSecret removes the secret and ignores one that is gone' {
        $script:vault['SqlWizardSigningKey_7C2E91'] = [pscustomobject]@{ Id = 7; Name = 'SqlWizardSigningKey_7C2E91'; Value = 'x' }
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            Remove-SqlWizardSigningSecret -Name 'SqlWizardSigningKey_7C2E91'
            { Remove-SqlWizardSigningSecret -Name 'SqlWizardSigningKey_7C2E91' } | Should -Not -Throw
        }
        $script:vault.Count | Should -Be 0
        Should -Invoke -ModuleName $script:moduleName -CommandName Remove-PSUVariable -Times 1 -Exactly
    }

    It 'Refuses a name that is not a signing key secret' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            { Get-SqlWizardSigningSecret -Name 'SomeOtherSecret' } | Should -Throw
        }
    }
}
