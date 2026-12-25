BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    # PSU is not installed on build agents: define a stand-in where a command is missing and mock each one.
    # Every drawn control adds a record to $global:SqlWizardTestControls.
    $script:signatures = [ordered]@{
        'New-UDTabs'       = { param ($Tabs) }
        'New-UDTab'        = { param ($Text, $Content) }
        'New-UDElement'    = { param ($Tag, $Id, $Attributes, $Content) }
        'New-UDMarkdown'   = { param ($Id, $Children) }
        'New-UDCodeEditor' = { param ($Language, $Code, [switch]$ReadOnly, $Height, [switch]$HideMiniMap) }
    }
    $script:mocks = [ordered]@{
        'New-UDTabs'       = { & $Tabs }
        'New-UDTab'        = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Tab'; Text = $Text }); & $Content }
        'New-UDElement'    = { & $Content }
        'New-UDMarkdown'   = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Markdown'; Text = $Children }) }
        'New-UDCodeEditor' = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'CodeEditor'; Text = $Code; Language = $Language; ReadOnly = [bool]$ReadOnly }) }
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

Describe 'Show-SqlWizardAppRequestPreview' -Tag 'Unit' {
    BeforeEach {
        $global:SqlWizardTestControls = [System.Collections.Generic.List[object]]::new()
        foreach ($commandName in $script:mocks.Keys) {
            # Where PSU is installed, New-UDTab types Content as an Endpoint, which carries no script block to run.
            $untyped = if ($commandName -eq 'New-UDTab') { @{ RemoveParameterType = 'Content' } } else { @{} }
            Mock -ModuleName $script:moduleName -CommandName $commandName -MockWith $script:mocks[$commandName] @untyped
        }
    }

    It 'Renders the safe Markdown in the tab Preview and the source in a read-only Markdown editor' {
        $markdown = "# Requests for SQL-PRD-ERP-01, version 3`n`n### 1. Register <b>SQLN1</b>"

        Show-SqlWizardAppRequestPreview -Markdown $markdown

        @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Tab').Text | Should -Be @('Preview', 'Markdown')
        ($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Markdown').Text | Should -BeExactly "# Requests for SQL-PRD-ERP-01, version 3`n`n### 1. Register &lt;b>SQLN1&lt;/b>"
        $editor = $global:SqlWizardTestControls | Where-Object -Property Control -EQ 'CodeEditor'
        $editor.Text | Should -BeExactly $markdown
        $editor.Language | Should -BeExactly 'markdown'
        $editor.ReadOnly | Should -BeTrue
    }
}
