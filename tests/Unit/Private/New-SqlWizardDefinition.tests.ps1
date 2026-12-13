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

    It 'Reports a site profile of another customer as not found' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $siteId = [guid]::NewGuid().ToString()
            $environmentId = [guid]::NewGuid().ToString()
            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'INSERT INTO EnvironmentProfile (Id, CustomerId, Name, Settings) VALUES ($Id, $CustomerId, ''Dev'', ''{}'');' -Parameter @{ Id = $environmentId; CustomerId = $Data.FabrikamId }
                $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'INSERT INTO SiteProfile (Id, EnvironmentProfileId, Name, Settings) VALUES ($Id, $EnvironmentId, ''Site1'', ''{}'');' -Parameter @{ Id = $siteId; EnvironmentId = $environmentId }
            }
            finally {
                $connection.Dispose()
            }

            { New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'SQL-Site' -Owner 'x' -SiteProfileId $siteId } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }
}
