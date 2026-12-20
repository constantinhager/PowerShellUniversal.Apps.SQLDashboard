BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The bundled native SQLite library is the Windows x64 build.
Describe 'New-SqlWizardDefinition' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'definition.db')
    }

    It 'Creates a definition without versions for an author' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $definition = New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'SQL-Dev-01' -Owner 'DBA team'

            $definition.CustomerName | Should -Be 'Contoso'
            $definition.LatestVersion | Should -Be 0
            $definition.CreatedBy | Should -Be 'alice'
        }
    }

    It 'Refuses a reader' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { New-SqlWizardDefinition -Context $Data.ContosoReader -CustomerId $Data.ContosoId -Name 'SQL-Reader' -Owner 'x' } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }

    It 'Refuses a duplicate name within a customer but allows it for another customer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'SQL-Twin' -Owner 'x'

            { New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'sql-twin' -Owner 'x' } | Should -Throw '*UNIQUE constraint failed*'
            (New-SqlWizardDefinition -Context $Data.FabrikamAuthor -CustomerId $Data.FabrikamId -Name 'SQL-Twin' -Owner 'x').CustomerName | Should -Be 'Fabrikam'
        }
    }

    It 'Records the chosen profiles, at most one per layer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $environment = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $application = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Application' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Prod' -Confirm:$false
            $dev = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Dev' -Confirm:$false
            $erp = New-SqlWizardProfile -Context $Data.Admin -LayerId $application.Id -Name 'ERP' -Confirm:$false

            $definition = New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'SQL-ERP' -Owner 'x' -ProfileId $erp.Id, $prod.Id
            $definition.Profiles.ProfileName | Should -Be @('Prod', 'ERP')
            $definition.ProfileSummary | Should -Be 'Prod, ERP'

            { New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'SQL-Two' -Owner 'x' -ProfileId $prod.Id, $dev.Id } | Should -Throw -ExceptionType ([System.ArgumentException])
            @(Get-SqlWizardDefinition -Context $Data.ContosoAuthor | Where-Object -Property Name -EQ 'SQL-Two') | Should -BeNullOrEmpty
        }
    }

    It 'Reports a profile of another customer as not found' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $layer = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.FabrikamId -Name 'Site' -Confirm:$false
            $site = New-SqlWizardProfile -Context $Data.Admin -LayerId $layer.Id -Name 'Site1' -Confirm:$false

            { New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'SQL-Site' -Owner 'x' -ProfileId $site.Id } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }
}
