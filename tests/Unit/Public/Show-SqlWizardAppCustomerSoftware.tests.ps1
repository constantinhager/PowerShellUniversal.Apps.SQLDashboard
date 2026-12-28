BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')

    # PSU is not installed on build agents: define a stand-in where a command is missing and mock each one.
    # Pester runs the real command for a command called inside its own mock, so only top-level controls are checked.
    $script:signatures = [ordered]@{
        'New-UDAlert'       = { param ($Severity, $Text, [switch]$Dense) }
        'New-UDTypography'  = { param ($Text, $Variant, $Sx, [switch]$GutterBottom) }
        'New-UDGrid'        = { param ([switch]$Container, [switch]$Item, $Spacing, $ExtraSmallSize, $MediumSize, $Children) }
        'New-UDTable'       = { param ($Data, $Columns, [switch]$Dense, [switch]$RemoveCard) }
        'New-UDTableColumn' = { param ($Property, $Title, $OnRender) }
    }
    $script:mocks = [ordered]@{
        'New-UDAlert'       = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Alert'; Value = $Text }) }
        'New-UDTypography'  = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Typography'; Value = $Text }) }
        'New-UDGrid'        = { }
        'New-UDTable'       = { $global:SqlWizardTestControls.Add([pscustomobject]@{ Control = 'Table'; Value = $Data }) }
        'New-UDTableColumn' = { @{ Title = $Title } }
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

Describe 'Show-SqlWizardAppCustomerSoftware' -Tag 'Unit' {
    BeforeEach {
        $global:SqlWizardTestControls = [System.Collections.Generic.List[object]]::new()
        foreach ($commandName in $script:mocks.Keys) {
            Mock -ModuleName $script:moduleName -CommandName $commandName -MockWith $script:mocks[$commandName]
        }
        $script:software = [pscustomobject]@{
            CustomerId   = [guid]::NewGuid().ToString()
            CustomerName = 'Contoso'
            ManagedBy    = 'Customer'
            CanEdit      = $true
            SsmsVersion  = '22.14.0'
            GlobalSsms   = '22.13.2'
            RequiredSsms = '22.14.0'
            SsmsSource   = 'Own'
            LayoutPath   = '\\contoso-fs1\media\SSMS'
            Archives     = @(
                [pscustomobject]@{ Name = 'MaintenanceSolution'; Label = 'Ola Hallengren maintenance solution'; SourceUrl = 'https://example.test/ola'; Source = 'Own'; Present = $true; Commit = 'a' * 40; Updated = [datetime]'2026-12-27'; GitHubStatus = 'Current' }
                [pscustomobject]@{ Name = 'WhoIsActive'; Label = 'sp_WhoIsActive'; SourceUrl = 'https://example.test/wia'; Source = 'MSP'; Present = $true; Commit = $null; Updated = [datetime]'2026-12-10'; GitHubStatus = 'Unknown' }
                [pscustomobject]@{ Name = 'FirstResponderKit'; Label = 'First Responder Kit'; SourceUrl = 'https://example.test/frk'; Source = 'MSP'; Present = $false; Commit = $null; Updated = $null; GitHubStatus = 'Missing' }
            )
        }
    }

    It 'Lists each tool with the archive the customer''s packages carry' {
        Show-SqlWizardAppCustomerSoftware -Software $script:software -RefreshId 'view'

        $rows = @(($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Table').Value)
        $rows.Name | Should -Be @('MaintenanceSolution', 'WhoIsActive', 'FirstResponderKit')
        $rows.Source | Should -Be @('Own', 'MSP', 'MSP')
        $rows.Commit | Should -Be @('aaaaaaa', '', '')
        $rows.Stored | Should -Be @('2026-12-27', '2026-12-10', '')
        @($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Alert') | Should -BeNullOrEmpty
    }

    It 'Says who changes the values when the user may only read them' {
        $script:software.CanEdit = $false

        Show-SqlWizardAppCustomerSoftware -Software $script:software

        ($global:SqlWizardTestControls | Where-Object -Property Control -EQ 'Alert').Value | Should -BeExactly 'Read-only. Contoso manages its software; its Admin role or a PSU Administrator changes it.'
    }
}
