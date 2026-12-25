BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    # PowerShell Universal is not installed on build agents; stub Get-UDElement so it can be mocked.
    $script:stubbedCommands = foreach ($commandName in 'Get-UDElement') {
        if (-not (Get-Command -Name $commandName -ErrorAction SilentlyContinue)) {
            $null = New-Item -Path "Function:\global:$commandName" -Value {
                [CmdletBinding()]
                param ($Id)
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
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardAppProfileEditorMode' -Tag 'Unit' {
    It 'Reads one mode per team and turns Not set into an empty value' {
        Mock -ModuleName $script:moduleName -CommandName Get-UDElement -MockWith {
            switch ($Id) {
                'profileMode-AD' { @{ value = 'Handoff' } }
                'profileMode-Network' { @{ value = 'NotSet' } }
                default { $null }
            }
        }

        $modes = Get-SqlWizardAppProfileEditorMode -Team 'AD', 'Network', 'Cloud'

        $modes['AD'] | Should -Be 'Handoff'
        $modes['Network'] | Should -Be ''
        $modes['Cloud'] | Should -Be ''
        (Get-SqlWizardAppProfileEditorMode).Count | Should -Be 0
    }
}
