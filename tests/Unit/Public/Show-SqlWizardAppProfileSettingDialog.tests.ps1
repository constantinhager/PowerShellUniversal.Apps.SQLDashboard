BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    # The app commands only work inside a PSU app, and PSU is not installed on build agents: define a stand-in where
    # a command is missing, and mock each one so it returns a record of its call. Show-UDModal runs its content,
    # as PSU does, and keeps what it returns in $global:SqlWizardTestModal.
    $script:signatures = [ordered]@{
        'New-UDTypography'   = { param ($Text, $Variant, [switch]$GutterBottom, $Sx) }
        'New-UDTableColumn'  = { param ($Property, $Title, $OnRender) }
        'New-UDTable'        = { param ($Data, [switch]$Dense, [switch]$RemoveCard, $Columns) }
        'New-UDButton'       = { param ($Text, $Variant, $Size, $Style, $Color, $OnClick) }
        'Show-UDModal'       = { param ($Header, $Content, $Footer) }
        'New-UDSelect'       = { param ($Id, $Label, $Variant, $DefaultValue, [switch]$FullWidth, $Option) }
        'New-UDSelectOption' = { param ($Name, $Value) }
        'New-UDCheckBox'     = { param ($Id, $Label, $Checked) }
        'New-UDTextbox'      = { param ($Id, $Label, $Value, [switch]$Multiline, $Rows, $HelperText, [switch]$FullWidth) }
    }
    $script:mocks = [ordered]@{
        'New-UDTypography'   = { [pscustomobject]@{ Control = 'Typography'; Text = $Text } }
        # New-UDTable takes its columns as hashtables.
        'New-UDTableColumn'  = { @{ Control = 'Column'; Property = $Property; OnRender = $OnRender } }
        'New-UDTable'        = { [pscustomobject]@{ Control = 'Table'; Data = $Data; Columns = $Columns } }
        'New-UDButton'       = { [pscustomobject]@{ Control = 'Button'; Text = $Text; OnClick = $OnClick } }
        'Show-UDModal'       = { $global:SqlWizardTestModal = @(& $Content) }
        'New-UDSelect'       = { [pscustomobject]@{ Control = 'Select'; Id = $Id; DefaultValue = $DefaultValue; Options = @(& $Option) } }
        'New-UDSelectOption' = { [pscustomobject]@{ Control = 'Option'; Name = $Name; Value = $Value } }
        'New-UDCheckBox'     = { [pscustomobject]@{ Control = 'CheckBox'; Id = $Id; Checked = $Checked } }
        'New-UDTextbox'      = { [pscustomobject]@{ Control = 'Textbox'; Id = $Id; Value = $Value; Multiline = [bool]$Multiline } }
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
    Remove-Variable -Name 'SqlWizardTestModal' -Scope Global -ErrorAction SilentlyContinue
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}
Describe 'Show-SqlWizardAppProfileSettingDialog' -Tag 'Unit' {
    BeforeEach {
        foreach ($commandName in $script:mocks.Keys) {
            Mock -ModuleName $script:moduleName -CommandName $commandName -MockWith $script:mocks[$commandName]
        }
    }

    BeforeEach {
        $global:SqlWizardTestModal = $null
    }

    It 'Offers <Expected> for a setting of kind <Kind>' -ForEach @(
        @{ Kind = 'Text'; Setting = 'domain'; Value = 'lab.local'; Expected = 'Textbox' }
        @{ Kind = 'Integer'; Setting = 'tcpPort'; Value = 1500; Expected = 'Textbox' }
        @{ Kind = 'Choice'; Setting = 'edition'; Value = 'Standard'; Expected = 'Select' }
        @{ Kind = 'Boolean'; Setting = 'installSsms'; Value = $true; Expected = 'CheckBox' }
        @{ Kind = 'ChoiceList'; Setting = 'optionalTools'; Value = @('WhoIsActive'); Expected = 'CheckBox,CheckBox,CheckBox' }
        @{ Kind = 'List'; Setting = 'sysadminGroups'; Value = @('LAB\DBA'); Expected = 'Textbox' }
        @{ Kind = 'Account'; Setting = 'engineAccount'; Value = @{ type = 'Gmsa'; name = 'LAB\sqlsvc$' }; Expected = 'Select,Textbox,Textbox' }
    ) {
        Show-SqlWizardAppProfileSettingDialog -Kind Environment -ProfileId 'p1' -ProfileName 'Prod' -SettingName $Setting -CurrentValue $Value -RefreshId 'view'

        $controls = @($global:SqlWizardTestModal | Where-Object -Property Control -NE 'Typography')
        $controls.Control -join ',' | Should -Be $Expected
    }

    It 'Fills the inputs with the current value' {
        Show-SqlWizardAppProfileSettingDialog -Kind Site -ProfileId 's1' -ProfileName 'Frankfurt' -SettingName 'optionalTools' -CurrentValue @('WhoIsActive') -RefreshId 'view'
        ($global:SqlWizardTestModal | Where-Object -Property Id -EQ 'profileSettingChoice-WhoIsActive').Checked | Should -BeTrue
        ($global:SqlWizardTestModal | Where-Object -Property Id -EQ 'profileSettingChoice-FirstResponderKit').Checked | Should -BeFalse

        Show-SqlWizardAppProfileSettingDialog -Kind Site -ProfileId 's1' -ProfileName 'Frankfurt' -SettingName 'sysadminGroups' -CurrentValue @('LAB\SQL-Admins', 'LAB\DBA') -RefreshId 'view'
        ($global:SqlWizardTestModal | Where-Object -Property Control -EQ 'Textbox').Value | Should -Be "LAB\SQL-Admins`nLAB\DBA"
    }

    It 'Refuses a name that is not a wizard answer' {
        { Show-SqlWizardAppProfileSettingDialog -Kind Baseline -ProfileName 'the baseline' -SettingName 'colour' -RefreshId 'view' } | Should -Throw -ExceptionType ([System.ArgumentException])
    }
}