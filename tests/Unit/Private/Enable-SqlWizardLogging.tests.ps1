BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Enable-SqlWizardLogging' -Tag 'Unit' {
    BeforeAll {
        $script:logPath = Join-Path -Path $TestDrive -ChildPath 'logs'
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Logging.Path'
        Set-PSFConfig -FullName 'SqlInstallWizard.Logging.Path' -Value $script:logPath
    }

    AfterAll {
        Set-PSFLoggingProvider -Name 'logfile' -InstanceName 'SqlInstallWizard' -Enabled $false
        Wait-PSFMessage
        # The provider closes its file shortly after the instance is disabled; TestDrive cleanup needs it closed.
        $deadline = (Get-Date).AddSeconds(30)
        foreach ($file in Get-ChildItem -LiteralPath $script:logPath -File -ErrorAction SilentlyContinue) {
            while ((Get-Date) -lt $deadline) {
                try {
                    [System.IO.File]::Open($file.FullName, 'Open', 'ReadWrite', 'None').Dispose()
                    break
                }
                catch {
                    Start-Sleep -Milliseconds 250
                }
            }
        }
        Set-PSFConfig -FullName 'SqlInstallWizard.Logging.Path' -Value $script:originalPath
    }

    It 'Writes messages of the module as JSON lines with UTC times to a daily file' {
        # Logging is asynchronous: flush what earlier tests queued before the instance starts.
        Wait-PSFMessage
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            Enable-SqlWizardLogging
        }
        # A real module function logs, as in the app.
        $null = Update-SqlWizardDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'logged.db')
        Write-PSFMessage -Level Verbose -Message 'outside the module' -Tag 'Audit'
        Wait-PSFMessage

        $file = Get-ChildItem -LiteralPath $script:logPath -Filter 'app-*.json'
        $file.Name | Should -Match '^app-\d{4}-\d{2}-\d{2}\.json$'
        $lines = @(Get-Content -LiteralPath $file.FullName | ConvertFrom-Json)
        $migration = $lines | Where-Object -FilterScript { $_.Data.Migration -eq '0001-initial.sql' -and $_.Data.DatabasePath -like '*logged.db' }
        $migration | Should -Not -BeNullOrEmpty
        $migration.Tags | Should -Match 'Audit'
        $lines.Message | Should -Not -Contain 'outside the module'
        Get-Content -LiteralPath $file.FullName -Raw | Should -Match '"Timestamp":"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z"'
    }
}
