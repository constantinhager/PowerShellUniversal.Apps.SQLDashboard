BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    # PSU is not installed on build agents: define a stand-in where a command is missing and mock each one.
    # Every drawn control adds a record to $global:SqlWizardTestControls.
    $script:signatures = [ordered]@{
        'New-UDElement'    = { param ($Tag, $Id, $Attributes, $Content) }
        'New-UDTypography' = { param ($Text, $Variant, $Sx, [switch]$GutterBottom) }
        'New-UDAlert'      = { param ($Severity, $Text, [switch]$Dense) }
    }
    $script:mocks = [ordered]@{
        'New-UDElement'    = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = "Element:$Tag"; Severity = $null; Text = [string](& $Content) }) }
        'New-UDTypography' = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Typography'; Severity = $null; Text = $Text }) }
        'New-UDAlert'      = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Alert'; Severity = $Severity; Text = $Text }) }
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
Describe 'Show-SqlWizardAppStepDetail' -Tag 'Unit' {
    BeforeEach {
        $global:SqlWizardTestControls = [System.Collections.Generic.List[object]]::new()
        foreach ($commandName in $script:mocks.Keys) {
            Mock -ModuleName $script:moduleName -CommandName $commandName -MockWith $script:mocks[$commandName]
        }
        $script:step = [pscustomobject]@{
            Name = 'MarkerFile'; Version = '1.0.0'; Description = 'Writes a text file.'; Owner = 'SQL Install Wizard'; OwnerTeam = 'SQL'
            Phase = 'PostInstall'; Order = 900; Scope = 'EveryNode'; Topologies = [string[]]@('Standalone', 'AG'); ExecutionModes = [string[]]@('Execute', 'Handoff')
            RequiresReboot = $false; DependsOn = [string[]]@(); Hash = 'ab12'; Parameters = @(@{ Name = 'Text'; Type = 'string'; Required = $false; Help = 'The line to write.' })
        }
    }

    It 'Draws the manifest facts and the parameters' {
        Show-SqlWizardAppStepDetail -Step $script:step
        $texts = @($global:SqlWizardTestControls.Text)

        $texts | Should -Contain 'Writes a text file.'
        $texts | Should -Contain 'Phase and order: PostInstall 900'
        $texts | Should -Contain 'Topologies: Standalone, AG'
        $texts | Should -Contain 'Depends on: nothing'
        $texts | Should -Contain 'Text (string, optional): The line to write.'
        @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Element:pre') | Should -BeNullOrEmpty
    }

    It 'Shows the README as plain text in a pre element, never as HTML' {
        Show-SqlWizardAppStepDetail -Step $script:step -Readme '<script>alert(1)</script>'

        $pre = @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Element:pre')
        $pre.Count | Should -Be 1
        $pre[0].Text | Should -Be '<script>alert(1)</script>'
    }
}