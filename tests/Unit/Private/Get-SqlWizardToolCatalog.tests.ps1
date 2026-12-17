BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardToolCatalog' -Tag 'Unit' {
    It 'Lists the three tools of step 8 with a GitHub archive each' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $catalog = @(Get-SqlWizardToolCatalog)

            $catalog.Name | Should -Be @('MaintenanceSolution', 'WhoIsActive', 'FirstResponderKit')
            $catalog.SourceUrl | ForEach-Object -Process { $_ | Should -BeLike 'https://github.com/*.zip' }
            foreach ($entry in $catalog) {
                $entry.SourceUrl | Should -Be "https://github.com/$($entry.Repository)/archive/refs/heads/$($entry.Branch).zip"
            }
            $catalog | ForEach-Object -Process { @($_.FolderPattern).Count | Should -BeGreaterThan 0 }
        }
    }

    It 'Returns one tool by name' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $tool = Get-SqlWizardToolCatalog -Name 'FirstResponderKit'

            $tool.Label | Should -Be 'First Responder Kit'
            'SQL-Server-First-Responder-Kit-main' | Should -BeLike $tool.FolderPattern[0]
        }
    }
}
