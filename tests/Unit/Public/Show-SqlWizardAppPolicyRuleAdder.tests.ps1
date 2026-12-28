BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')

    # PSU is not installed on build agents: define a stand-in where a command is missing and mock each one.
    $script:signatures = [ordered]@{
        'New-UDElement'    = { param ($Tag, $Id, $Attributes, $Content) }
        'New-UDTypography' = { param ($Text, $Variant, $Sx) }
        'New-UDButton'     = { param ($Text, $Variant, $Size, $Color, $OnClick) }
    }
    $script:mocks = [ordered]@{
        'New-UDElement'    = { & $Content }
        'New-UDTypography' = { }
        'New-UDButton'     = { $global:SqlWizardTestControls.Add($Text) }
    }
    $script:stubbedCommands = foreach ($commandName in $script:signatures.Keys) {
        if (-not (Get-Command -Name $commandName -ErrorAction SilentlyContinue)) {
            $null = New-Item -Path "Function:\global:$commandName" -Value (Get-SqlWizardTestUdSignature -Name $commandName -Fallback $script:signatures[$commandName])
            $commandName
        }
    }
}

AfterAll {
    foreach ($commandName in $script:stubbedCommands) {
        Remove-Item -Path "Function:\global:$commandName" -ErrorAction SilentlyContinue
    }
    Remove-Variable -Name 'SqlWizardTestControls' -Scope Global -ErrorAction SilentlyContinue
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Show-SqlWizardAppPolicyRuleAdder' -Tag 'Unit' {
    BeforeEach {
        $global:SqlWizardTestControls = [System.Collections.Generic.List[object]]::new()
        foreach ($commandName in $script:mocks.Keys) {
            Mock -ModuleName $script:moduleName -CommandName $commandName -MockWith $script:mocks[$commandName]
        }
    }

    It 'Draws + Rule while closed' {
        Show-SqlWizardAppPolicyRuleAdder -Field ([pscustomobject]@{ Name = 'maxDop'; Kind = 'Integer'; PolicyTypes = [string[]]@('Lock', 'Range', 'Required') })

        @($global:SqlWizardTestControls) | Should -Be @('+ Rule')
    }

    It 'Offers <Buttons> for <Name>, never Lock' -ForEach @(
        @{ Name = 'maxDop'; Kind = 'Integer'; Types = @('Lock', 'Range', 'Required'); Buttons = @('Range', 'Required', 'Cancel') }
        @{ Name = 'authenticationMode'; Kind = 'Choice'; Types = @('Lock', 'Required', 'Forbidden'); Buttons = @('Required', 'Forbidden', 'Cancel') }
        @{ Name = 'memoryLeftMB'; Kind = 'Computed'; Types = @('Range'); Buttons = @('At least', 'Cancel') }
    ) {
        Show-SqlWizardAppPolicyRuleAdder -Field ([pscustomobject]@{ Name = $Name; Kind = $Kind; PolicyTypes = [string[]]$Types }) -Open

        @($global:SqlWizardTestControls) | Should -Be $Buttons
    }
}
