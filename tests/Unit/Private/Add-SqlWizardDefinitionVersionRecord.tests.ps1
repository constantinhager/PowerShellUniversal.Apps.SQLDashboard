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
Describe 'Add-SqlWizardDefinitionVersionRecord' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'record.db')
        $script:version = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'SQL-Record'
    }

    It 'Continues the version numbers of the definition inside one transaction' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; DefinitionId = $script:version.DefinitionId } -ScriptBlock {
            param ($Data, $DefinitionId)
            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                $transaction = $connection.BeginTransaction()
                $recordParameters = @{
                    Connection   = $connection
                    Transaction  = $transaction
                    DefinitionId = $DefinitionId
                    Topology     = 'Standalone'
                    SqlVersion   = '2025'
                    Answers      = @{}
                    Node         = @(@{ ComputerName = 'SQL9' })
                    UserName     = 'alice'
                }
                $null = Add-SqlWizardDefinitionVersionRecord @recordParameters
                $null = Add-SqlWizardDefinitionVersionRecord @recordParameters
                $transaction.Commit()
                $transaction.Dispose()
            }
            finally {
                $connection.Dispose()
            }

            (Get-SqlWizardDefinitionVersion -Context $Data.Admin -DefinitionId $DefinitionId).Version | Should -Be @(3, 2, 1)
        }
    }

    It 'Rejects a node without a computer name' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; DefinitionId = $script:version.DefinitionId } -ScriptBlock {
            param ($Data, $DefinitionId)
            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                $transaction = $connection.BeginTransaction()
                { Add-SqlWizardDefinitionVersionRecord -Connection $connection -Transaction $transaction -DefinitionId $DefinitionId -Topology Standalone -SqlVersion '2022' -Answers @{} -Node @(@{ MemoryGB = 8 }) -UserName 'alice' } | Should -Throw '*has no ComputerName*'
                $transaction.Rollback()
                $transaction.Dispose()
            }
            finally {
                $connection.Dispose()
            }
        }
    }
}
