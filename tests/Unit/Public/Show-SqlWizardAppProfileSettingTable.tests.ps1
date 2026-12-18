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
Describe 'Show-SqlWizardAppProfileSettingTable' -Tag 'Unit' {
    BeforeEach {
        foreach ($commandName in $script:mocks.Keys) {
            Mock -ModuleName $script:moduleName -CommandName $commandName -MockWith $script:mocks[$commandName]
        }
    }

    It 'Lists the profile''s settings in step order with the baseline values they override' {
        $output = @(Show-SqlWizardAppProfileSettingTable -Kind Environment -ProfileId 'p1' -ProfileName 'Prod' -Settings @{ maxDop = 4; tcpPort = 1500 } -BaselineSettings @{ tcpPort = 1433 } -CanEdit $true -RefreshId 'view')

        $table = $output | Where-Object -Property Control -EQ 'Table'
        $table.Data.Name | Should -Be @('tcpPort', 'maxDop')
        $table.Data[0].Value | Should -Be '1500'
        $table.Data[0].Baseline | Should -Be '1433'
        $table.Columns.Property | Should -Be @('Step', 'Label', 'Value', 'Baseline', 'Name')
        ($output | Where-Object -Property Control -EQ 'Button').Text | Should -Be '+ Add setting'
    }

    It 'Shows neither actions nor the add button to a user who cannot edit' {
        $output = @(Show-SqlWizardAppProfileSettingTable -Kind Site -ProfileId 's1' -ProfileName 'Prod / Frankfurt' -Settings @{ domain = 'lab.local' } -CanEdit $false -RefreshId 'view')

        ($output | Where-Object -Property Control -EQ 'Table').Columns.Property | Should -Be @('Step', 'Label', 'Value', 'Baseline')
        $output | Where-Object -Property Control -EQ 'Button' | Should -BeNullOrEmpty
    }

    It 'Says that the layers below apply when the profile holds no settings' {
        $output = @(Show-SqlWizardAppProfileSettingTable -Kind Baseline -ProfileName 'the baseline' -Settings @{} -CanEdit $true -RefreshId 'view')

        ($output | Where-Object -Property Control -EQ 'Typography').Text | Should -Be 'No settings: the wizard answers apply.'
        $output | Where-Object -Property Control -EQ 'Table' | Should -BeNullOrEmpty
    }
}