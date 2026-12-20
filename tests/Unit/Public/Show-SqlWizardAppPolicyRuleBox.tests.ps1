BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    # PSU is not installed on build agents: define a stand-in where a command is missing and mock each one. Containers run
    # their children; every input adds a record of its call to $global:SqlWizardTestControls.
    $script:signatures = [ordered]@{
        'New-UDElement'      = { param ($Tag, $Id, $Attributes, $Content) }
        'New-UDTypography'   = { param ($Text, $Variant, $Sx) }
        'New-UDCheckBox'     = { param ($Id, $Label, $Checked, [switch]$Disabled) }
        'New-UDTextbox'      = { param ($Id, $Variant, [switch]$Multiline, $Rows, [switch]$Disabled, $Placeholder, $Value, $Sx) }
        'New-UDSelect'       = { param ($Id, $Variant, [switch]$Multiple, [switch]$Checkbox, [switch]$Disabled, $DefaultValue, $Sx, $Option) }
        'New-UDSelectOption' = { param ($Name, $Value) }
    }
    $script:mocks = [ordered]@{
        'New-UDElement'      = { & $Content }
        'New-UDTypography'   = { }
        'New-UDCheckBox'     = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Id = $Id; Label = $Label; Value = $Checked; Disabled = [bool]$Disabled }) }
        'New-UDTextbox'      = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Id = $Id; Value = $Value; Disabled = [bool]$Disabled }) }
        'New-UDSelect'       = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Id = $Id; Value = $DefaultValue; Options = @(& $Option); Disabled = [bool]$Disabled }) }
        'New-UDSelectOption' = { "$Name=$Value" }
    }
    $script:stubbedCommands = foreach ($commandName in $script:signatures.Keys) {
        if (-not (Get-Command -Name $commandName -ErrorAction SilentlyContinue)) {
            $null = New-Item -Path "Function:\global:$commandName" -Value $script:signatures[$commandName]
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

Describe 'Show-SqlWizardAppPolicyRuleBox' -Tag 'Unit' {
    BeforeEach {
        $global:SqlWizardTestControls = [System.Collections.Generic.List[object]]::new()
        foreach ($commandName in $script:mocks.Keys) {
            Mock -ModuleName $script:moduleName -CommandName $commandName -MockWith $script:mocks[$commandName]
        }
        $script:controls = {
            $byId = @{}
            foreach ($control in $global:SqlWizardTestControls) { $byId[$control.Id] = $control }
            $byId
        }
    }

    It 'Draws a row per rule type with the stored rule filled in' {
        $field = [pscustomobject]@{
            Name = 'maxDop'; Kind = 'Integer'; PolicyTypes = [string[]]@('Lock', 'Range', 'Required'); PolicyChoices = [string[]]@()
            Rules = @{ Range = @{ setting = 'maxDop'; type = 'Range'; min = 1; max = 8; reason = 'Standard 4.2' } }
        }

        Show-SqlWizardAppPolicyRuleBox -Field $field
        $byId = & $script:controls

        @($byId.Keys | Sort-Object) | Should -Be @('profileSetting-maxDop-rule-Lock-reason', 'profileSetting-maxDop-rule-Range', 'profileSetting-maxDop-rule-Range-max', 'profileSetting-maxDop-rule-Range-min', 'profileSetting-maxDop-rule-Range-reason', 'profileSetting-maxDop-rule-Required', 'profileSetting-maxDop-rule-Required-reason')
        $byId['profileSetting-maxDop-rule-Range'].Value | Should -BeTrue
        $byId['profileSetting-maxDop-rule-Range-min'].Value | Should -Be '1'
        $byId['profileSetting-maxDop-rule-Range-max'].Value | Should -Be '8'
        $byId['profileSetting-maxDop-rule-Range-reason'].Value | Should -Be 'Standard 4.2'
        $byId['profileSetting-maxDop-rule-Required'].Value | Should -BeFalse
    }

    It 'Offers the account types as forbidden choices by their readable names' {
        $field = [pscustomobject]@{
            Name = 'engineAccount'; Kind = 'Account'; PolicyTypes = [string[]]@('Lock', 'Required', 'Forbidden'); PolicyChoices = [string[]]@('Gmsa', 'DomainUser', 'Virtual')
            Rules = @{ Forbidden = @{ setting = 'engineAccount'; type = 'Forbidden'; values = @('Virtual') } }
        }

        Show-SqlWizardAppPolicyRuleBox -Field $field
        $byId = & $script:controls

        $byId['profileSetting-engineAccount-rule-Forbidden-values'].Value | Should -Be @('Virtual')
        $byId['profileSetting-engineAccount-rule-Forbidden-values'].Options | Should -Be @('gMSA=Gmsa', 'Domain user=DomainUser', 'Virtual account=Virtual')
    }

    It 'Asks only for a minimum on the memory left for Windows, and disables every input when asked' {
        $field = [pscustomobject]@{ Name = 'memoryLeftMB'; Kind = 'Computed'; PolicyTypes = [string[]]@('Range'); PolicyChoices = [string[]]@(); Rules = @{} }

        Show-SqlWizardAppPolicyRuleBox -Field $field -Disabled
        $byId = & $script:controls

        @($byId.Keys | Sort-Object) | Should -Be @('profileSetting-memoryLeftMB-rule-Range', 'profileSetting-memoryLeftMB-rule-Range-min', 'profileSetting-memoryLeftMB-rule-Range-reason')
        $byId['profileSetting-memoryLeftMB-rule-Range'].Label | Should -Be 'At least (MB)'
        @($global:SqlWizardTestControls | Where-Object -Property Disabled -EQ $false) | Should -BeNullOrEmpty
    }

    It 'Takes forbidden text values one per line' {
        $field = [pscustomobject]@{
            Name = 'collation'; Kind = 'Text'; PolicyTypes = [string[]]@('Forbidden'); PolicyChoices = [string[]]@()
            Rules = @{ Forbidden = @{ setting = 'collation'; type = 'Forbidden'; values = @('A', 'B') } }
        }

        Show-SqlWizardAppPolicyRuleBox -Field $field

        (& $script:controls)['profileSetting-collation-rule-Forbidden-values'].Value | Should -Be "A`nB"
    }
}
