BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')

    # PSU is not installed on build agents: define a stand-in where a command is missing and mock each one.
    $script:signatures = [ordered]@{
        'New-UDButton' = { param ($Text, $Icon, $Variant, $Size, $Style, $OnClick) }
        'New-UDIcon'   = { param ($Icon) }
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
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The dialog runs in PowerShell Universal; here only the button it draws is checked.
Describe 'Show-SqlWizardAppResultUpload' -Tag 'Unit' {
    It 'Draws one button with the given text and the upload icon' {
        Mock -ModuleName $script:moduleName -CommandName New-UDIcon -MockWith { "icon:$Icon" }
        Mock -ModuleName $script:moduleName -CommandName New-UDButton -MockWith { [pscustomobject]@{ Text = $Text; Icon = $Icon } }

        $button = Show-SqlWizardAppResultUpload -Text 'Upload inventory' -RefreshId 'inventoryView'

        $button.Text | Should -BeExactly 'Upload inventory'
        $button.Icon | Should -BeExactly 'icon:Upload'
    }
}
