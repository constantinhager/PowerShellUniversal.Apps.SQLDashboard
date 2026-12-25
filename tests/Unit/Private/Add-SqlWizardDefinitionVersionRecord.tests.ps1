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
                    Layers       = [pscustomobject]@{ Baseline = @{}; Profiles = @() }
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

    It 'Keeps the layers with the version and makes their profiles the definition''s choice' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; DefinitionId = $script:version.DefinitionId } -ScriptBlock {
            param ($Data, $DefinitionId)
            $environment = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Prod' -Settings @{ maxDop = 8 } -Confirm:$false
            $layers = [pscustomobject]@{
                Baseline = @{ tcpPort = 1433 }
                Profiles = @(
                    [pscustomobject]@{ LayerId = $environment.Id; LayerName = 'Environment'; ProfileId = $prod.Id; ProfileName = 'Prod'; Settings = @{ maxDop = 8 } }
                    [pscustomobject]@{ LayerId = 'gone'; LayerName = 'Site'; ProfileId = 'removed-profile'; ProfileName = 'Old'; Settings = @{} }
                )
            }
            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                $transaction = $connection.BeginTransaction()
                $versionId = Add-SqlWizardDefinitionVersionRecord -Connection $connection -Transaction $transaction -DefinitionId $DefinitionId -Topology Standalone -SqlVersion '2025' -Answers @{} -Node @(@{ ComputerName = 'SQL9' }) -Layers $layers -UserName 'alice'
                $transaction.Commit()
                $transaction.Dispose()
            }
            finally {
                $connection.Dispose()
            }

            $version = Get-SqlWizardDefinitionVersion -Context $Data.Admin -Id $versionId
            $version.Layers.Baseline['tcpPort'] | Should -Be 1433
            $version.Layers.Profiles.Origin | Should -Be @('Environment Prod', 'Site Old')
            $version.Layers.Profiles[0].Settings['maxDop'] | Should -Be 8
            # Only a profile that still exists becomes the definition's choice.
            (Get-SqlWizardDefinition -Context $Data.Admin -Id $DefinitionId).Profiles.ProfileId | Should -Be @($prod.Id)
        }
    }

    It 'Rejects a node without a computer name' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; DefinitionId = $script:version.DefinitionId } -ScriptBlock {
            param ($Data, $DefinitionId)
            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                $transaction = $connection.BeginTransaction()
                { Add-SqlWizardDefinitionVersionRecord -Connection $connection -Transaction $transaction -DefinitionId $DefinitionId -Topology Standalone -SqlVersion '2022' -Answers @{} -Node @(@{ MemoryGB = 8 }) -Layers ([pscustomobject]@{ Baseline = @{}; Profiles = @() }) -UserName 'alice' } | Should -Throw '*has no ComputerName*'
                $transaction.Rollback()
                $transaction.Dispose()
            }
            finally {
                $connection.Dispose()
            }
        }
    }
}
