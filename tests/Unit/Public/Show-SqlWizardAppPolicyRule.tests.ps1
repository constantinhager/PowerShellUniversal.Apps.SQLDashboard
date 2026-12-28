BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')

    # PSU is not installed on build agents: define a stand-in where a command is missing and mock each one. Containers run
    # their children; every input and button adds a record of its call to $global:SqlWizardTestControls.
    $script:signatures = [ordered]@{
        'New-UDElement'      = { param ($Tag, $Id, $Attributes, $Content) }
        'New-UDTypography'   = { param ($Text, $Variant, $Sx) }
        'New-UDTextbox'      = { param ($Id, $Variant, [switch]$Multiline, $Rows, [switch]$Disabled, $Placeholder, $Value, $Sx, $Style) }
        'New-UDSelect'       = { param ($Id, $Variant, [switch]$Multiple, [switch]$Checkbox, [switch]$Disabled, $DefaultValue, $Sx, $Option) }
        'New-UDSelectOption' = { param ($Name, $Value) }
        'New-UDButton'       = { param ($Text, $Variant, $Size, $Color, $OnClick) }
    }
    $script:mocks = [ordered]@{
        'New-UDElement'      = { & $Content }
        'New-UDTypography'   = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Typography'; Id = $null; Value = $Text }) }
        'New-UDTextbox'      = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Textbox'; Id = $Id; Value = $Value; Disabled = [bool]$Disabled }) }
        'New-UDSelect'       = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Select'; Id = $Id; Value = $DefaultValue; Options = @(& $Option); Disabled = [bool]$Disabled }) }
        'New-UDSelectOption' = { "$Name=$Value" }
        'New-UDButton'       = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Button'; Id = $null; Value = $Text }) }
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

Describe 'Show-SqlWizardAppPolicyRule' -Tag 'Unit' {
    BeforeEach {
        $global:SqlWizardTestControls = [System.Collections.Generic.List[object]]::new()
        foreach ($commandName in $script:mocks.Keys) {
            Mock -ModuleName $script:moduleName -CommandName $commandName -MockWith $script:mocks[$commandName]
        }
        $script:byId = {
            $found = @{}
            foreach ($control in $global:SqlWizardTestControls | Where-Object -Property Id) { $found[$control.Id] = $control }
            $found
        }
    }

    It 'Draws a stored range with its marker, bounds, reason, and Remove' {
        $field = [pscustomobject]@{ Name = 'maxDop'; Kind = 'Integer'; PolicyChoices = [string[]]@(); Rules = @{ Range = @{ setting = 'maxDop'; type = 'Range'; min = 1; max = 8; reason = 'Standard 4.2' } } }

        Show-SqlWizardAppPolicyRule -Field $field -Type 'Range'
        $controls = & $script:byId

        @($controls.Keys | Sort-Object) | Should -Be @('profileSetting-maxDop-rule-Range', 'profileSetting-maxDop-rule-Range-max', 'profileSetting-maxDop-rule-Range-min', 'profileSetting-maxDop-rule-Range-reason')
        $controls['profileSetting-maxDop-rule-Range'].Value | Should -Be 'on'
        $controls['profileSetting-maxDop-rule-Range-min'].Value | Should -Be '1'
        $controls['profileSetting-maxDop-rule-Range-max'].Value | Should -Be '8'
        $controls['profileSetting-maxDop-rule-Range-reason'].Value | Should -Be 'Standard 4.2'
        @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Button').Value | Should -Be @('Remove')
    }

    It 'Draws a new rule empty' {
        $field = [pscustomobject]@{ Name = 'tlsThumbprint'; Kind = 'Text'; PolicyChoices = [string[]]@(); Rules = @{} }

        Show-SqlWizardAppPolicyRule -Field $field -Type 'Required'
        $controls = & $script:byId

        @($controls.Keys | Sort-Object) | Should -Be @('profileSetting-tlsThumbprint-rule-Required', 'profileSetting-tlsThumbprint-rule-Required-reason')
        $controls['profileSetting-tlsThumbprint-rule-Required-reason'].Value | Should -Be ''
    }

    It 'Offers the account types as forbidden choices by their readable names' {
        $field = [pscustomobject]@{ Name = 'engineAccount'; Kind = 'Account'; PolicyChoices = [string[]]@('Gmsa', 'DomainUser', 'Virtual'); Rules = @{ Forbidden = @{ setting = 'engineAccount'; type = 'Forbidden'; values = @('Virtual') } } }

        Show-SqlWizardAppPolicyRule -Field $field -Type 'Forbidden'
        $values = (& $script:byId)['profileSetting-engineAccount-rule-Forbidden-values']

        $values.Value | Should -Be @('Virtual')
        $values.Options | Should -Be @('gMSA=Gmsa', 'Domain user=DomainUser', 'Virtual account=Virtual')
    }

    It 'Takes forbidden text values one per line' {
        $field = [pscustomobject]@{ Name = 'collation'; Kind = 'Text'; PolicyChoices = [string[]]@(); Rules = @{ Forbidden = @{ setting = 'collation'; type = 'Forbidden'; values = @('A', 'B') } } }

        Show-SqlWizardAppPolicyRule -Field $field -Type 'Forbidden'

        (& $script:byId)['profileSetting-collation-rule-Forbidden-values'].Value | Should -Be "A`nB"
    }

    It 'Asks only for a minimum on the memory left for Windows, and shows a rule disabled without Remove' {
        $field = [pscustomobject]@{ Name = 'memoryLeftMB'; Kind = 'Computed'; PolicyChoices = [string[]]@(); Rules = @{ Range = @{ setting = 'memoryLeftMB'; type = 'Range'; min = 4096 } } }

        Show-SqlWizardAppPolicyRule -Field $field -Type 'Range' -Disabled
        $controls = & $script:byId

        $controls.ContainsKey('profileSetting-memoryLeftMB-rule-Range-max') | Should -BeFalse
        $controls['profileSetting-memoryLeftMB-rule-Range-min'].Disabled | Should -BeTrue
        @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Typography').Value | Should -Contain 'At least (MB)'
        @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Button') | Should -BeNullOrEmpty
    }
}
