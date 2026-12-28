BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')

    # The app commands only work inside a PSU app, and PSU is not installed on build agents: define a stand-in where
    # a command is missing, and mock each one. Containers run their children; every other control adds a record of
    # its call to $global:SqlWizardTestControls.
    $script:signatures = [ordered]@{
        'New-UDCard'         = { param ($Content) }
        'New-UDStack'        = { param ($Direction, $Spacing, $AlignItems, $JustifyContent, [switch]$FullWidth, $Children) }
        'New-UDGrid'         = { param ([switch]$Container, [switch]$Item, $Spacing, $AlignItems, $ExtraSmallSize, $MediumSize, $Style, $Children) }
        'New-UDTypography'   = { param ($Text, $Variant, $Sx) }
        'New-UDChip'         = { param ($Label, $Size, $Variant, $Color, $Icon) }
        'New-UDButton'       = { param ($Text, $Variant, $Size, $Color, $OnClick) }
        'New-UDSwitch'       = { param ($Id, $Label, $Size, $Checked, [switch]$Disabled, $OnChange) }
        'New-UDCheckBox'     = { param ($Id, $Label, $Checked, [switch]$Disabled) }
        'New-UDIcon'         = { param ($Icon, $Size) }
        'New-UDRadioGroup'   = { param ($Id, $Value, [switch]$Disabled, $Sx, $Children) }
        'New-UDRadio'        = { param ($Label, $Value) }
        'New-UDSelect'       = { param ($Id, $Variant, [switch]$FullWidth, [switch]$Multiple, [switch]$Checkbox, [switch]$Disabled, $DefaultValue, $Sx, $Option, $OnChange) }
        'New-UDElement'      = { param ($Tag, $Id, $Attributes, $Content) }
        'New-UDSelectOption' = { param ($Name, $Value) }
        'New-UDTextbox'      = { param ($Id, $Variant, [switch]$Multiline, $Rows, [switch]$FullWidth, [switch]$Disabled, $Placeholder, $Value, $Sx, $Style) }
        'New-UDAutocomplete' = { param ($Id, $Variant, $Options, [switch]$FullWidth, [switch]$Disabled, $Value) }
        'New-UDAlert'        = { param ($Severity, $Text) }
        'New-UDDynamic'      = { param ($Id, $Content) }
    }
    $script:mocks = [ordered]@{
        'New-UDCard'         = { & $Content }
        'New-UDStack'        = { & $Children }
        'New-UDGrid'         = { & $Children }
        'New-UDTypography'   = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Typography'; Text = $Text }) }
        'New-UDChip'         = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Chip'; Text = $Label }) }
        'New-UDButton'       = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Button'; Text = $Text }) }
        'New-UDSwitch'       = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Switch'; Id = $Id; Value = $Checked; Disabled = [bool]$Disabled }) }
        'New-UDCheckBox'     = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'CheckBox'; Id = $Id; Value = $Checked; Disabled = [bool]$Disabled }) }
        'New-UDIcon'         = { }
        'New-UDRadioGroup'   = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'RadioGroup'; Id = $Id; Value = $Value; Disabled = [bool]$Disabled }) }
        'New-UDRadio'        = { }
        'New-UDSelect'       = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Select'; Id = $Id; Value = $DefaultValue; Options = @(& $Option); Disabled = [bool]$Disabled }) }
        'New-UDSelectOption' = { $Value }
        'New-UDElement'      = { & $Content }
        'New-UDTextbox'      = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Textbox'; Id = $Id; Value = $Value; Disabled = [bool]$Disabled }) }
        'New-UDAutocomplete' = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Autocomplete'; Id = $Id; Value = $Value; Options = @($Options); Disabled = [bool]$Disabled }) }
        'New-UDAlert'        = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Alert'; Text = $Text }) }
        'New-UDDynamic'      = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Dynamic'; Name = $Id }) }
    }
    $script:stubbedCommands = foreach ($commandName in $script:signatures.Keys) {
        if (-not (Get-Command -Name $commandName -ErrorAction SilentlyContinue)) {
            $null = New-Item -Path "Function:\global:$commandName" -Value (Get-SqlWizardTestUdSignature -Name $commandName -Fallback $script:signatures[$commandName])
            $commandName
        }
    }

    function New-TestEditor {
        param ([bool]$CanEdit, [System.Collections.IDictionary]$Account, [switch]$Collation)
        $field = {
            param ($Step, $Name, $Kind, $IsSet, $Value, $Inherited, $Choices)
            [pscustomobject]@{
                Step = $Step; StepTitle = "Step $Step"; Name = $Name; Label = "Label of $Name"; Help = "Help of $Name"; Kind = $Kind
                Choices = [string[]]@($Choices); IsSet = $IsSet; Value = $Value; Inherited = $Inherited; InheritedFrom = $(if ($Inherited) { 'baseline' } else { '' })
            }
        }
        [pscustomobject]@{
            PSTypeName = 'SqlWizard.ProfileEditor'
            Kind       = 'Profile'
            Id         = 'p1'
            Name       = 'Prod'
            LayerName  = 'Environment'
            CustomerId = 'c1'
            Path       = 'Profiles > Contoso > Environment > Prod'
            CanEdit    = $CanEdit
            SetCount   = 3
            Fields     = @(
                & $field 2 'edition' 'Choice' $false $null 'Standard' @('Standard', 'Enterprise')
                & $field 6 'tcpPort' 'Integer' $true 1500 '1433' $null
                & $field 6 'registerSpn' 'Boolean' $false $null 'Yes' $null
                & $field 6 'openFirewall' 'Boolean' $true $false '' $null
                & $field 8 'optionalTools' 'ChoiceList' $true @() '' @('WhoIsActive')
                if ($Collation) {
                    & $field 3 'collation' 'Text' $true 'Latin1_General_CI_AS' '' $null
                }
                if ($Account) {
                    & $field 4 'engineAccount' 'Account' ($Account.Count -gt 0) $Account '' @('Gmsa', 'DomainUser', 'Virtual')
                }
            )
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

Describe 'Show-SqlWizardAppProfileEditor' -Tag 'Unit' {
    BeforeEach {
        $global:SqlWizardTestControls = [System.Collections.Generic.List[object]]::new()
        foreach ($commandName in $script:mocks.Keys) {
            Mock -ModuleName $script:moduleName -CommandName $commandName -MockWith $script:mocks[$commandName]
        }
    }

    It 'Draws one card per wizard step with an input for each field' {
        Show-SqlWizardAppProfileEditor -Editor (New-TestEditor -CanEdit $true) -BackUrl '/profiles'

        Should -Invoke -ModuleName $script:moduleName -CommandName New-UDCard -Times 6 -Exactly
        $ids = @($global:SqlWizardTestControls | Where-Object -Property Id).Id
        $ids | Should -Be @('profileSetting-edition', 'profileSetting-tcpPort', 'profileSetting-registerSpn', 'profileSetting-openFirewall', 'profileSetting-optionalTools', 'profileChannel')
        ($global:SqlWizardTestControls | Where-Object -Property Id -EQ 'profileChannel').Value | Should -BeExactly 'NotSet'
        ($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Dynamic').Name | Should -BeLike 'signingKeys-*'
    }

    It 'Draws one mode per owner team of a profile, Not set where the profile sets none, and SQL fixed at Execute' {
        $editor = New-TestEditor -CanEdit $true
        $editor | Add-Member -NotePropertyName 'OwnerTeams' -NotePropertyValue @('AD', 'Network')
        $editor | Add-Member -NotePropertyName 'ExecutionModes' -NotePropertyValue @{ AD = 'Handoff' }

        Show-SqlWizardAppProfileEditor -Editor $editor -BackUrl '/profiles'

        $groups = @($global:SqlWizardTestControls | Where-Object -FilterScript { $_.Control -eq 'RadioGroup' -and $_.Id -like 'profileMode-*' })
        $groups.Id | Should -Be @('profileMode-AD', 'profileMode-Network')
        $groups.Value | Should -Be @('Handoff', 'NotSet')
        $groups.Disabled | Should -Be @($false, $false)
        $texts = @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Typography').Text
        $texts | Should -Contain 'Execute, always'
        $texts | Should -Contain 'Execution modes per owner team'
    }

    It 'Says so when the customer has no owner teams' {
        Show-SqlWizardAppProfileEditor -Editor (New-TestEditor -CanEdit $true) -BackUrl '/profiles'

        @($global:SqlWizardTestControls | Where-Object -FilterScript { $_.Control -eq 'RadioGroup' -and $_.Id -like 'profileMode-*' }) | Should -BeNullOrEmpty
        (@($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Typography').Text -like 'This customer has no owner teams yet*') | Should -Not -BeNullOrEmpty
    }

    It 'Shows what a field sets, Inherit where it sets nothing, and (none) for an empty list' {
        Show-SqlWizardAppProfileEditor -Editor (New-TestEditor -CanEdit $true) -BackUrl '/profiles'

        $controls = @{}
        foreach ($control in $global:SqlWizardTestControls | Where-Object -Property Id) {
            $controls[$control.Id] = $control
        }
        $controls['profileSetting-edition'].Value | Should -Be 'inherit'
        $controls['profileSetting-edition'].Options | Should -Be @('inherit', 'Standard', 'Enterprise')
        $controls['profileSetting-tcpPort'].Value | Should -Be '1500'
        $controls['profileSetting-registerSpn'].Value | Should -Be 'Inherit'
        $controls['profileSetting-openFirewall'].Value | Should -Be 'No'
        $controls['profileSetting-optionalTools'].Value | Should -Be @('(none)')
    }

    It 'Writes the inherited value and the explanation of each field' {
        Show-SqlWizardAppProfileEditor -Editor (New-TestEditor -CanEdit $true) -BackUrl '/profiles'

        $texts = @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Typography').Text
        $texts | Should -Contain 'baseline: 1433'
        $texts | Should -Contain 'baseline: Standard'
        $texts | Should -Contain 'Help of tcpPort'
        $texts | Should -Contain 'Settings of Prod'
        @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Chip').Text | Should -Contain '3 of 5 set'
    }

    It 'Names the layer of the profile and has no separate media row' {
        Show-SqlWizardAppProfileEditor -Editor (New-TestEditor -CanEdit $true) -BackUrl '/profiles'

        @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Chip').Text | Should -Contain 'Layer Environment'
        @($global:SqlWizardTestControls | Where-Object -Property Id -EQ 'profileMediaMode') | Should -BeNullOrEmpty
    }

    It 'Shows for an account of type <Type> only the fields <Fields>' -ForEach @(
        @{ Type = 'Gmsa'; Account = @{ type = 'Gmsa'; name = 'LAB\sqlsvc$' }; Fields = @('profileSetting-engineAccount-name') }
        @{ Type = 'DomainUser'; Account = @{ type = 'DomainUser'; name = 'LAB\sqlsvc'; secretName = 'sqlsvc' }; Fields = @('profileSetting-engineAccount-name', 'profileSetting-engineAccount-secretName') }
        @{ Type = 'Virtual'; Account = @{ type = 'Virtual' }; Fields = @() }
        @{ Type = 'inherit'; Account = @{}; Fields = @() }
    ) {
        Show-SqlWizardAppProfileEditor -Editor (New-TestEditor -CanEdit $true -Account $Account) -BackUrl '/profiles'

        ($global:SqlWizardTestControls | Where-Object -Property Id -EQ 'profileSetting-engineAccount-type').Value | Should -Be $Type
        $shown = @($global:SqlWizardTestControls | Where-Object -Property Id -Like 'profileSetting-engineAccount-*' | Where-Object -Property Id -NE 'profileSetting-engineAccount-type' | ForEach-Object -Process { $_.Id })
        ($shown -join ',') | Should -Be ($Fields -join ',')
    }

    It 'Draws the collation as a pick list of the SQL Server collations' {
        Show-SqlWizardAppProfileEditor -Editor (New-TestEditor -CanEdit $true -Collation) -BackUrl '/profiles'
        $collation = @($global:SqlWizardTestControls | Where-Object -Property Id -EQ 'profileSetting-collation')
        $collation.Count | Should -Be 1
        $collation[0].Control | Should -Be 'Autocomplete'
        $collation[0].Value | Should -Be 'Latin1_General_CI_AS'
        $collation[0].Options | Should -Contain 'SQL_Latin1_General_CP1_CI_AS'
    }

    It 'Offers Cancel and Save to an editor' {
        Show-SqlWizardAppProfileEditor -Editor (New-TestEditor -CanEdit $true) -BackUrl '/profiles'

        @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Button').Text | Should -Be @('Cancel', 'Save')
        @($global:SqlWizardTestControls | Where-Object -Property Disabled) | Should -BeNullOrEmpty
    }

    It 'Shows a reader disabled fields, a Back button, and no Save' {
        Show-SqlWizardAppProfileEditor -Editor (New-TestEditor -CanEdit $false) -BackUrl '/profiles'

        @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Button').Text | Should -Be @('Back')
        @($global:SqlWizardTestControls | Where-Object -Property Id | Where-Object -Property Disabled -EQ $false) | Should -BeNullOrEmpty
        @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Chip').Text | Should -Contain 'View only'
    }

    It 'Has no Cancel button without a page to return to' {
        Show-SqlWizardAppProfileEditor -Editor (New-TestEditor -CanEdit $true) -RefreshId 'baselineView'

        @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Button').Text | Should -Be @('Save')
    }

    It 'Shows the Locked switch with its reason, a box with Remove for each stored rule, and + Rule' {
        $editor = New-TestEditor -CanEdit $true
        foreach ($field in $editor.Fields) {
            $field | Add-Member -NotePropertyMembers @{ PolicyTypes = [string[]]@(); PolicyChoices = [string[]]@(); Rules = @{} }
        }
        $tcpPort = $editor.Fields | Where-Object -Property Name -EQ 'tcpPort'
        $tcpPort.PolicyTypes = [string[]]@('Lock', 'Range', 'Required')
        $tcpPort.Rules = @{ Lock = @{ setting = 'tcpPort'; type = 'Lock'; value = 1500 }; Range = @{ setting = 'tcpPort'; type = 'Range'; min = 1024 } }
        ($editor.Fields | Where-Object -Property Name -EQ 'edition').PolicyTypes = [string[]]@('Lock', 'Required', 'Forbidden')

        Show-SqlWizardAppProfileEditor -Editor $editor -BackUrl '/profiles'

        $controls = @{}
        foreach ($control in $global:SqlWizardTestControls | Where-Object -Property Id) {
            $controls[$control.Id] = $control
        }
        $controls['profileSetting-tcpPort-lock'].Value | Should -BeTrue
        $controls['profileSetting-tcpPort-lock-reason'].Value | Should -Be ''
        $controls['profileSetting-tcpPort-rule-Range'].Value | Should -Be 'on'
        $controls['profileSetting-tcpPort-rule-Range-min'].Value | Should -Be '1024'
        $controls.ContainsKey('profileSetting-tcpPort-rule-Required') | Should -BeFalse
        $controls['profileSetting-edition-lock'].Value | Should -BeFalse
        $controls.ContainsKey('profileSetting-edition-lock-reason') | Should -BeFalse
        $controls.ContainsKey('profileSetting-edition-rule-Forbidden') | Should -BeFalse
        @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Button').Text | Should -Be @('Cancel', 'Save', '+ Rule', 'Remove', '+ Rule')
    }
}