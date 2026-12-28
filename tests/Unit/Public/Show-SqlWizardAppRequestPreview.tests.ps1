BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')

    # PSU is not installed on build agents: define a stand-in where a command is missing and mock each one.
    # Every drawn control adds a record to $global:SqlWizardTestControls.
    $script:signatures = [ordered]@{
        'New-UDElement'  = { param ($Tag, $Id, $Attributes, $Content) }
        'New-UDMarkdown' = { param ($Id, $Children) }
    }
    $script:mocks = [ordered]@{
        'New-UDElement'  = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Element'; Text = $Tag }); & $Content }
        'New-UDMarkdown' = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Markdown'; Text = $Children }) }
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

Describe 'Show-SqlWizardAppRequestPreview' -Tag 'Unit' {
    BeforeEach {
        $global:SqlWizardTestControls = [System.Collections.Generic.List[object]]::new()
        foreach ($commandName in $script:mocks.Keys) {
            Mock -ModuleName $script:moduleName -CommandName $commandName -MockWith $script:mocks[$commandName]
        }
    }

    It 'Renders the safe Markdown in a scrolling box and offers no editor' {
        $markdown = "# Requests for SQL-PRD-ERP-01, version 3`n`n### 1. Register <b>SQLN1</b>"

        Show-SqlWizardAppRequestPreview -Markdown $markdown

        @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Markdown').Text | Should -BeExactly @("# Requests for SQL-PRD-ERP-01, version 3`n`n### 1. Register &lt;b>SQLN1&lt;/b>")
        @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Element').Text | Should -Be @('div')
    }
}
