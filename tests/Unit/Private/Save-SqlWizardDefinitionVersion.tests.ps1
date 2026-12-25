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
Describe 'Save-SqlWizardDefinitionVersion' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeEach {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath "$([guid]::NewGuid()).db")
        $script:definitionId = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            (New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'SQL-Save' -Owner 'x').Id
        }
        $script:answers = New-SqlWizardTestAnswers
        $script:node = New-SqlWizardTestNode -ComputerName 'SQL1'
    }

    It 'Adds a new version on every save and keeps the earlier ones unchanged' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:definitionId; Answers = $script:answers; Node = $script:node } -ScriptBlock {
            param ($Data, $Id, $Answers, $Node)
            $Answers['maxDop'] = 4
            $first = Save-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $Id -Topology Standalone -SqlVersion '2022' -Answers $Answers -Node @($Node)
            $Answers['maxDop'] = 8
            $second = Save-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $Id -Topology Standalone -SqlVersion '2022' -Answers $Answers -Node @($Node)

            $first.Version | Should -Be 1
            $second.Version | Should -Be 2
            (Get-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -Id $first.Id).Answers.maxDop | Should -Be 4
        }
    }

    It 'Removes the caller''s draft of the definition' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:definitionId; Answers = $script:answers; Node = $script:node } -ScriptBlock {
            param ($Data, $Id, $Answers, $Node)
            Set-SqlWizardDefinitionDraft -Context $Data.ContosoAuthor -DefinitionId $Id -CurrentStep 5 -Answers $Answers
            $null = Save-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $Id -Topology Standalone -SqlVersion '2022' -Answers $Answers -Node @($Node)

            Get-SqlWizardDefinitionDraft -Context $Data.ContosoAuthor -DefinitionId $Id | Should -BeNullOrEmpty
        }
    }

    It 'Stores several standalone nodes in the given order' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:definitionId; Answers = $script:answers } -ScriptBlock {
            param ($Data, $Id, $Answers)
            $version = Save-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $Id -Topology Standalone -SqlVersion '2022' -Answers $Answers -Node @(@{ ComputerName = 'SQL2' }, @{ ComputerName = 'SQL1'; MemoryGB = 64 })

            $version.Nodes.ComputerName | Should -Be @('SQL2', 'SQL1')
            $version.Nodes[1].NodeOrder | Should -Be 2
            $version.Nodes[1].MemoryGB | Should -Be 64
        }
    }

    It 'Refuses a reader before validating' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:definitionId } -ScriptBlock {
            param ($Data, $Id)
            { Save-SqlWizardDefinitionVersion -Context $Data.ContosoReader -DefinitionId $Id -Topology Standalone -SqlVersion '2022' -Answers @{} -Node @(@{ ComputerName = 'SQL1' }) } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }

    It 'Refuses an invalid definition, lists its errors, and saves nothing' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:definitionId; Answers = $script:answers; Node = $script:node } -ScriptBlock {
            param ($Data, $Id, $Answers, $Node)
            $Answers['tcpPort'] = 80
            $caught = $null
            try {
                $null = Save-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $Id -Topology Standalone -SqlVersion '2008' -Answers $Answers -Node @($Node)
            }
            catch {
                $caught = $_.Exception
            }

            $caught | Should -BeOfType [System.ArgumentException]
            $caught.Data['ValidationErrors'].Field | Should -Be @('sqlVersion', 'tcpPort')
        }
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table DefinitionVersion | Should -Be 0
    }

    It 'Leaves saved versions and their nodes unchangeable in the database' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:definitionId; Answers = $script:answers; Node = $script:node } -ScriptBlock {
            param ($Data, $Id, $Answers, $Node)
            $version = Save-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $Id -Topology Standalone -SqlVersion '2022' -Answers $Answers -Node @($Node)
            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                { Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'UPDATE DefinitionVersion SET Answers = ''{}'' WHERE Id = $Id;' -Parameter @{ Id = $version.Id } } | Should -Throw '*immutable*'
                { Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'DELETE FROM Node;' } | Should -Throw '*immutable*'
            }
            finally {
                $connection.Dispose()
            }
        }
    }

    It 'Keeps the chosen profiles with the version and refuses one that no longer exists' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; DefinitionId = $script:definitionId; Answers = $script:answers; Node = $script:node } -ScriptBlock {
            param ($Data, $DefinitionId, $Answers, $Node)
            $layer = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $layer.Id -Name 'Prod' -Settings @{ maxDop = 8 } -Confirm:$false

            $saved = Save-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $DefinitionId -Topology Standalone -SqlVersion '2022' -Answers $Answers -Node @($Node) -ProfileId $prod.Id
            $saved.Layers.Profiles.Origin | Should -Be @('Environment Prod')
            $saved.Layers.Profiles[0].Settings['maxDop'] | Should -Be 8
            (Get-SqlWizardDefinition -Context $Data.ContosoAuthor -Id $DefinitionId).ProfileSummary | Should -Be 'Prod'

            { Save-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $DefinitionId -Topology Standalone -SqlVersion '2022' -Answers $Answers -Node @($Node) -ProfileId 'removed-profile' } | Should -Throw -ExceptionType ([System.ArgumentException]) -ExpectedMessage '*no longer exists*'
            @(Get-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $DefinitionId).Count | Should -Be 1
        }
    }

    It 'Pins the mode a chosen profile sets for a step''s owner team, and keeps the modes in the version''s copy (P43, P44)' {
        $teamIds = Initialize-SqlWizardTestTeamStep -Data $script:data -Root (Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid()))
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; DefinitionId = $script:definitionId; Answers = $script:answers; Node = $script:node; TeamIds = $teamIds } -ScriptBlock {
            param ($Data, $DefinitionId, $Answers, $Node, $TeamIds)
            $null = New-SqlWizardOwnerTeam -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'AD' -Confirm:$false
            $layer = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $layer.Id -Name 'Prod' -Confirm:$false
            $null = Set-SqlWizardProfile -Context $Data.Admin -Id $prod.Id -ExecutionMode @{ AD = 'Handoff' } -Confirm:$false
            $customStep = @(@{ stepVersionId = $TeamIds['AdThing']; mode = 'Execute'; parameters = @{} })

            $saved = Save-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $DefinitionId -Topology Standalone -SqlVersion '2022' -Answers $Answers -Node @($Node) -ProfileId $prod.Id -CustomStep $customStep
            $saved.CustomSteps[0].Mode | Should -Be 'Handoff'
            $saved.Layers.Profiles[0].ExecutionModes['AD'] | Should -Be 'Handoff'

            $null = Set-SqlWizardProfile -Context $Data.Admin -Id $prod.Id -ExecutionMode @{ AD = 'Verify' } -Confirm:$false
            (Get-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -Id $saved.Id).Layers.Profiles[0].ExecutionModes['AD'] | Should -Be 'Handoff' -Because 'a saved version keeps the modes it was saved with'

            $verifierStep = @(@{ stepVersionId = $TeamIds['Verifier']; mode = 'Execute'; parameters = @{} })
            { Save-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $DefinitionId -Topology Standalone -SqlVersion '2022' -Answers $Answers -Node @($Node) -ProfileId $prod.Id -CustomStep $verifierStep } | Should -Throw -ExpectedMessage '*The profile Environment Prod sets the team AD to Verify, and the step offers only Execute*'
        }
    }
}
