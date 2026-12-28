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
        'New-UDAlert'      = { param ($Severity, $Text, [switch]$Dense) }
    }
    $script:mocks = [ordered]@{
        'New-UDElement'    = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = "Element:$Tag"; Severity = $null; Text = [string](& $Content) }) }
        'New-UDTypography' = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Typography'; Severity = $null; Text = $Text }) }
        'New-UDAlert'      = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Alert'; Severity = $Severity; Text = $Text }) }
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
Describe 'Show-SqlWizardAppStepImportResult' -Tag 'Unit' {
    BeforeEach {
        $global:SqlWizardTestControls = [System.Collections.Generic.List[object]]::new()
        foreach ($commandName in $script:mocks.Keys) {
            Mock -ModuleName $script:moduleName -CommandName $commandName -MockWith $script:mocks[$commandName]
        }
    }

    It 'Draws every reason of a refused version grouped by module and step, and the warnings apart' {
        $check = [pscustomobject]@{
            Errors   = [string[]]@('Secret scan: Steps/Firewall/README.md line 12 looks like PasswordAssignment; a step module must not hold a secret.')
            Warnings = [string[]]@()
            Steps    = @(
                [pscustomobject]@{ Name = 'Firewall'; Manifest = $null; Errors = [string[]]@('Idempotent is $false: a step must be safe to run again, so the library refuses it.'); Warnings = [string[]]@() }
                [pscustomobject]@{ Name = 'Tls'; Manifest = @{ Version = '1.0.0' }; Errors = [string[]]@(); Warnings = [string[]]@('Tls.ps1 line 4: PSAvoidUsingWriteHost: Avoid Write-Host.') }
            )
        }
        $result = [pscustomobject]@{ Status = 'Refused'; ModuleName = 'SqlInstallSteps.Network'; Version = '1.4.0'; Check = $check; Reasons = [string[]]@($check.Errors[0], "Firewall: $($check.Steps[0].Errors[0])") }

        Show-SqlWizardAppStepImportResult -Result $result
        $controls = $global:SqlWizardTestControls

        $controls[0].Text | Should -BeLike '2 problems. Nothing was copied*'
        @($controls | Where-Object -Property Severity -EQ 'error').Text | Should -Be @($check.Errors[0], $check.Steps[0].Errors[0])
        @($controls | Where-Object -Property Severity -EQ 'warning').Text | Should -Be @('Warning (does not block): Tls.ps1 line 4: PSAvoidUsingWriteHost: Avoid Write-Host.')
        @($controls | Where-Object -Property Severity -EQ 'success').Text | Should -Be @('No problems.')
        @($controls | Where-Object -Property Control -EQ 'Typography').Text | Should -Contain 'Step Firewall'
    }

    It 'Draws a reason that came before any check, such as a failed download' {
        $result = [pscustomobject]@{ Status = 'Refused'; ModuleName = 'SqlInstallSteps.Lab'; Version = '9.0.0'; Check = $null; Reasons = [string[]]@('SqlInstallSteps.Lab 9.0.0 could not be fetched from Lab feed: not found') }

        Show-SqlWizardAppStepImportResult -Result $result

        @($global:SqlWizardTestControls | Where-Object -Property Severity -EQ 'error').Text | Should -Be @('SqlInstallSteps.Lab 9.0.0 could not be fetched from Lab feed: not found')
    }

    It 'Draws the steps of an imported version with their phase and owner team' {
        $check = [pscustomobject]@{ Errors = [string[]]@(); Warnings = [string[]]@(); Steps = @([pscustomobject]@{ Name = 'AvExclusion'; Manifest = @{ Version = '1.2.0'; Phase = 'PreInstall'; Order = 60; Scope = 'EveryNode'; OwnerTeam = 'Security' }; Errors = [string[]]@(); Warnings = [string[]]@() }) }
        $result = [pscustomobject]@{ Status = 'Imported'; ModuleName = 'SqlInstallSteps.Lab'; Version = '1.2.0'; Check = $check; Reasons = [string[]]@() }

        Show-SqlWizardAppStepImportResult -Result $result

        $global:SqlWizardTestControls[0].Text | Should -BeLike '1 step, enabled for no customer yet.*'
        @($global:SqlWizardTestControls | Where-Object -Property Severity -EQ 'success').Text | Should -Be @('1.2.0, PreInstall 60, EveryNode, owner team Security')
    }
}