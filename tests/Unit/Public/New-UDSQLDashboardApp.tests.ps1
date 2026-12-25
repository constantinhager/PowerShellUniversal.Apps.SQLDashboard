BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    # PowerShell Universal is not installed on build agents; stub its commands so they can be mocked.
    $script:stubbedCommands = foreach ($commandName in 'New-UDApp', 'New-UDPage', 'New-UDTypography') {
        if (-not (Get-Command -Name $commandName -ErrorAction SilentlyContinue)) {
            $null = New-Item -Path "Function:\global:$commandName" -Value {
                param ($Title, $Pages, $Name, $Url, $Content, $Text, $Variant, $Role, $HeaderBackgroundColor, $HeaderColor, $LoadNavigation)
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

Describe 'New-UDSQLDashboardApp' -Tag 'Unit' {
    BeforeAll {
        Mock -ModuleName $script:moduleName -CommandName Enable-SqlWizardLogging -MockWith { }
        Mock -ModuleName $script:moduleName -CommandName Update-SqlWizardDatabase -MockWith { }
        Mock -ModuleName $script:moduleName -CommandName Set-SqlWizardDataFolderAcl -MockWith { }
        Mock -ModuleName $script:moduleName -CommandName Initialize-SqlWizardStepLibrary -MockWith { }

        Mock -ModuleName $script:moduleName -CommandName New-UDPage -MockWith {
            "page:$Name"
        }

        Mock -ModuleName $script:moduleName -CommandName New-UDApp -MockWith {
            [pscustomobject]@{
                Title = $Title
                Pages = $Pages
            }
        }
    }

    It 'Returns the app built by dashboards/App.ps1' {
        $app = New-UDSQLDashboardApp

        $app.Title | Should -Be 'SQL Server Install Wizard'
        Should -Invoke -ModuleName $script:moduleName -CommandName New-UDApp -Times 1 -Exactly
        Should -Invoke -ModuleName $script:moduleName -CommandName Enable-SqlWizardLogging -Times 1 -Exactly
        Should -Invoke -ModuleName $script:moduleName -CommandName Update-SqlWizardDatabase -Times 1 -Exactly
        Should -Invoke -ModuleName $script:moduleName -CommandName Set-SqlWizardDataFolderAcl -Times 1 -Exactly -ParameterFilter { $Path.Count -eq 5 }
        Should -Invoke -ModuleName $script:moduleName -CommandName Initialize-SqlWizardStepLibrary -Times 1 -Exactly
    }

    It 'Starts the app with a warning when the sample step module cannot be imported' {
        Mock -ModuleName $script:moduleName -CommandName Initialize-SqlWizardStepLibrary -MockWith { throw 'Cache folder locked' }
        Mock -ModuleName $script:moduleName -CommandName Write-PSFMessage -MockWith { } -ParameterFilter { $Level -eq 'Warning' }

        (New-UDSQLDashboardApp).Title | Should -Be 'SQL Server Install Wizard'
        Should -Invoke -ModuleName $script:moduleName -CommandName Write-PSFMessage -Times 1 -Exactly -ParameterFilter { $Level -eq 'Warning' -and $Message -like '*sample step module*Cache folder locked*' }
    }

    It 'Starts the app with a warning when the data folder ACL cannot be set' {
        Mock -ModuleName $script:moduleName -CommandName Set-SqlWizardDataFolderAcl -MockWith { throw 'Access denied' }
        Mock -ModuleName $script:moduleName -CommandName Write-PSFMessage -MockWith { } -ParameterFilter { $Level -eq 'Warning' }

        $app = New-UDSQLDashboardApp

        $app.Title | Should -Be 'SQL Server Install Wizard'
        Should -Invoke -ModuleName $script:moduleName -CommandName Write-PSFMessage -Times 1 -Exactly -ParameterFilter { $Level -eq 'Warning' -and $Message -like '*Access denied*' }
    }

    It 'Passes every page under dashboards/pages to the app' {
        $app = New-UDSQLDashboardApp

        $app.Pages | Should -Contain 'page:Start'
        $app.Pages | Should -Contain 'page:Customers'
        $app.Pages | Should -Contain 'page:Wizard'
        Should -Invoke -ModuleName $script:moduleName -CommandName New-UDPage -Times 1 -Exactly -ParameterFilter { $Name -eq 'Customers' -and $Role -eq 'Administrator' }
    }
}
