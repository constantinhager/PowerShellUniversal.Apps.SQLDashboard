BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')

    # PSU is not installed on build agents: define a stand-in where a command is missing and mock each one.
    # Every drawn control adds a record to $global:SqlWizardTestControls.
    $script:signatures = [ordered]@{
        'New-UDElement'    = { param ($Tag, $Id, $Attributes, $Content) }
        'New-UDTypography' = { param ($Text, $Variant, $Sx, [switch]$GutterBottom) }
        'New-UDChip'       = { param ($Label, $Size, $Variant, $Color) }
        'New-UDMarkdown'   = { param ($Id, $Children) }
    }
    $script:mocks = [ordered]@{
        'New-UDElement'    = { & $Content }
        'New-UDTypography' = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Typography'; Text = $Text }) }
        'New-UDChip'       = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Chip'; Text = $Label }) }
        'New-UDMarkdown'   = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Markdown'; Text = $Children }) }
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

    It 'Draws the manifest facts, the modes as chips, and the parameters' {
        Show-SqlWizardAppStepDetail -Step $script:step
        $typography = @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Typography').Text
        $chips = @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Chip').Text

        $typography | Should -Contain 'Writes a text file.'
        $typography | Should -Contain 'PostInstall, order 900'
        $typography | Should -Contain 'Nothing'
        $typography | Should -Contain 'The line to write.'
        $chips | Should -Be @('Standalone', 'AG', 'Execute', 'Handoff', 'string', 'optional')
        @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Markdown') | Should -BeNullOrEmpty
    }

    It 'Renders the README as Markdown with HTML, images, and script links made harmless, and code left as written' {
        $readme = "# Title`n<script>alert(1)</script> ![logo](https://example.com/x.png) [click](javascript:alert(1))`n`nUse ``Test-SqlStep<Name>``.`n``````n<b>kept</b>`n``````"

        Show-SqlWizardAppStepDetail -Step $script:step -Readme $readme

        $markdown = @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Markdown')
        $markdown.Count | Should -Be 1
        $markdown[0].Text | Should -Be "# Title`n&lt;script>alert(1)&lt;/script> logo [click]()`n`nUse ``Test-SqlStep<Name>``.`n``````n<b>kept</b>`n``````"
    }
}