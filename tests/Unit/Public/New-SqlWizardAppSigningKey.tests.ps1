BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
    $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'

    # PowerShell Universal is not installed on build agents; stub its variable commands so they can be mocked.
    $script:stubbedCommands = foreach ($commandName in 'New-PSUVariable', 'Get-PSUVariable', 'Remove-PSUVariable') {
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
    if ($script:originalPath) {
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
    }
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The bundled native SQLite library is the Windows x64 build.
Describe 'New-SqlWizardAppSigningKey, Get-SqlWizardAppSigningKey, and Revoke-SqlWizardAppSigningKey' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeEach {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath "appkeys-$([guid]::NewGuid()).db")
        $script:signing = Initialize-SqlWizardTestSigningData -Data $script:data
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
        $script:vault = @{}
        Mock -ModuleName $script:moduleName -CommandName New-PSUVariable -MockWith { $script:vault[$Name] = [pscustomobject]@{ Id = 7; Name = $Name; Value = $Value } }
        Mock -ModuleName $script:moduleName -CommandName Get-PSUVariable -MockWith {
            $variable = $script:vault[$Name]
            if ($variable -and $ValueOnly) { $variable.Value } else { $variable }
        }
        Mock -ModuleName $script:moduleName -CommandName Remove-PSUVariable -MockWith { $script:vault.Remove($Variable.Name) }
    }

    It 'Lets the customer Admin create, list, rotate, and revoke keys, keeping the vault in step' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        $first = New-SqlWizardAppSigningKey -ProfileId $script:signing.ProdId -Confirm:$false
        $script:vault[$first.SecretName].Value | Should -BeExactly $first.Secret
        $second = New-SqlWizardAppSigningKey -ProfileId $script:signing.ProdId -Rotate -Confirm:$false
        @((Get-SqlWizardAppSigningKey -ProfileId $script:signing.ProdId).Status) | Should -Be @('Active', 'Retiring')

        (Revoke-SqlWizardAppSigningKey -KeyId $first.KeyId -Confirm:$false).Status | Should -BeExactly 'Revoked'
        $script:vault.Keys | Should -Be @($second.SecretName)
        @(Get-SqlWizardAppSigningKey).Count | Should -Be 0
    }

    It 'Refuses an Author of the customer and leaves the vault alone' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')

        { New-SqlWizardAppSigningKey -ProfileId $script:signing.ProdId -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        $script:vault.Count | Should -Be 0
    }
}
