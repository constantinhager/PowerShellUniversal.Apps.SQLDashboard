BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')

    # PSU is not installed on build agents: define a stand-in where a command is missing and mock each one.
    # Every drawn control adds a record to $global:SqlWizardTestControls. Pester runs the real command for a
    # New-UDElement inside a mocked New-UDElement, so only the outermost elements are recorded.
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

Describe 'Show-SqlWizardAppResultImport' -Tag 'Unit' {
    BeforeEach {
        $global:SqlWizardTestControls = [System.Collections.Generic.List[object]]::new()
        foreach ($commandName in $script:mocks.Keys) {
            Mock -ModuleName $script:moduleName -CommandName $commandName -MockWith $script:mocks[$commandName]
        }
        $script:base = @{ FileName = 'inventory-1.json'; DefinitionName = 'SQL-INV'; Version = 3; ContentHash = '5E19A0C7B2D4E5F6'; KeyId = 'k-7C2E91'; Collector = 'LAB\sqlinstall on RUN1'; CollectedAt = [datetime]::UtcNow }
    }

    It 'Draws every check of a refused inventory with its mark and the reason of the failed one' {
        $import = [pscustomobject](@{ Kind = 'Inventory'; Accepted = $false; Checks = @(
                    [pscustomobject]@{ Name = 'File'; Label = 'An inventory file of Install-SqlServer.ps1'; Passed = $true; Detail = '' }
                    [pscustomobject]@{ Name = 'Fresh'; Label = 'Collected within the last 24 hours'; Passed = $false; Detail = 'Collected 30 hours ago.' }
                    [pscustomobject]@{ Name = 'Nodes'; Label = 'Lists nodes of this package'; Passed = $null; Detail = '' }
                ) } + $script:base)

        Show-SqlWizardAppResultImport -Import $import
        $controls = $global:SqlWizardTestControls

        ($controls | Where-Object -Property Control -EQ 'Alert').Text | Should -BeExactly 'Refused, nothing changed. PSU accepts an inventory only when all of these hold:'
        $lines = @($controls | Where-Object -Property Control -EQ 'Element:div').Text
        $lines | Should -Contain "$([char]0x2714) An inventory file of Install-SqlServer.ps1"
        $lines | Should -Contain "$([char]0x2013) Lists nodes of this package"
        $lines | Where-Object -FilterScript { $_ -like "$([char]0x2718) Collected within the last 24 hours*" } | Should -Not -BeNullOrEmpty
    }

    It 'Draws each node of an accepted inventory with what changed' {
        $import = [pscustomobject](@{ Kind = 'Inventory'; Accepted = $true; Checks = @(); Nodes = @(
                    [pscustomobject]@{ ComputerName = 'SQLLabSQL2'; Ssms = @('22.13.2'); Instances = @('MSSQLSERVER 17.0.4015.4'); Error = ''; Stored = $true; Change = 'New node' }
                ) } + $script:base)

        Show-SqlWizardAppResultImport -Import $import
        $controls = $global:SqlWizardTestControls

        ($controls | Where-Object -Property Control -EQ 'Alert').Severity | Should -BeExactly 'success'
        @($controls | Where-Object -Property Control -EQ 'Element:table').Count | Should -Be 1
        @($controls | Where-Object -Property Control -EQ 'Typography').Text | Should -Contain "SQL-INV v3 $([char]0x00B7) content hash 5E19A0C7B2D4 $([char]0x00B7) key k-7C2E91 $([char]0x00B7) collected $($script:base.CollectedAt.ToLocalTime().ToString('yyyy-MM-dd HH:mm')) by LAB\sqlinstall on RUN1"
    }

    It 'Warns when PSU kept a newer inventory of every node' {
        $import = [pscustomobject](@{ Kind = 'Inventory'; Accepted = $true; Checks = @(); Nodes = @(
                    [pscustomobject]@{ ComputerName = 'SQLLabSQL2'; Ssms = @(); Instances = @(); Error = ''; Stored = $false; Change = 'PSU holds a newer inventory' }
                ) } + $script:base)

        Show-SqlWizardAppResultImport -Import $import

        ($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Alert').Severity | Should -BeExactly 'warning'
    }

    It 'Draws the status change of each request of an accepted check result' {
        $import = [pscustomobject](@{ Kind = 'CheckResult'; Accepted = $true; Checks = @(); Changes = @(
                    [pscustomobject]@{ Title = 'Create the gMSA'; Team = 'AD'; Outcome = 'Fulfilled'; From = 'Sent'; To = 'Verified'; Changed = $true; Note = '' }
                ) } + $script:base)

        Show-SqlWizardAppResultImport -Import $import

        ($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Alert').Severity | Should -BeExactly 'success'
        @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Element:table').Count | Should -Be 1
    }
}
