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
Describe 'Save-SqlWizardAppDraft' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'save-draft.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    BeforeEach {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        $script:definition = New-SqlWizardAppDefinition -CustomerId $script:data.ContosoId -Name "SQL-$([guid]::NewGuid().ToString('N').Substring(0, 8))" -Confirm:$false
    }

    It 'Saves a valid step 1 and records the next step' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        $value = @{ topology = 'Standalone'; domain = 'contoso.com'; nodes = @(@{ ComputerName = 'SQL01'; MemoryGB = '16' }) }

        $result = Save-SqlWizardAppDraft -DefinitionId $script:definition.Id -Step 1 -Value $value -NextStep 2 -Confirm:$false

        $result.Valid | Should -BeTrue
        $state = Get-SqlWizardAppDraft -DefinitionId $script:definition.Id
        $state.CurrentStep | Should -Be 2
        $state.Answers.domain | Should -Be 'contoso.com'
        $state.Nodes[0].MemoryGB | Should -Be 16
    }

    It 'Stores the volume table of step 5 and keeps it when step 1 is saved again' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        $nodes = @(@{ ComputerName = 'SQL01' }, @{ ComputerName = 'SQL02' })
        $null = Save-SqlWizardAppDraft -DefinitionId $script:definition.Id -Step 1 -Value @{ topology = 'Standalone'; domain = 'contoso.com'; nodes = $nodes } -Confirm:$false
        $paths = @{ dataPath = 'D:\Data'; logPath = 'D:\Log'; tempDbPath = 'D:\TempDB'; backupPath = 'D:\Backup' }

        $missing = Save-SqlWizardAppDraft -DefinitionId $script:definition.Id -Step 5 -Value ($paths + @{ nodeVolumes = @(@{ D = '100' }, @{ E = '50' }) }) -Confirm:$false
        $null = Save-SqlWizardAppDraft -DefinitionId $script:definition.Id -Step 1 -Value @{ topology = 'Standalone'; domain = 'contoso.com'; nodes = @(@{ ComputerName = 'SQL02'; MemoryGB = '8' }, @{ ComputerName = 'SQL01' }) } -Confirm:$false

        $missing.Errors.Message | Should -Contain 'Drive D: is not among the volumes of node SQL02.'
        $state = Get-SqlWizardAppDraft -DefinitionId $script:definition.Id
        $state.Nodes[0].ComputerName | Should -Be 'SQL02'
        $state.Nodes[0].Volumes[0].Letter | Should -Be 'E'
        $state.Nodes[1].Volumes[0].SizeGB | Should -Be 100
    }

    It 'Saves an invalid step, returns its errors, and keeps the user on that step' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        $value = @{ topology = 'Standalone'; domain = 'contoso.com'; nodes = @(@{ ComputerName = 'NAME-LONGER-THAN-15' }) }

        $result = Save-SqlWizardAppDraft -DefinitionId $script:definition.Id -Step 1 -Value $value -NextStep 2 -Confirm:$false

        $result.Valid | Should -BeFalse
        $result.Errors.Field | Should -Contain 'nodes[1].ComputerName'
        $state = Get-SqlWizardAppDraft -DefinitionId $script:definition.Id
        $state.CurrentStep | Should -Be 1
        $state.Nodes[0].ComputerName | Should -Be 'NAME-LONGER-THAN-15'
    }

    It 'Removes an answer whose field is emptied and keeps the answers of other steps' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        $null = Save-SqlWizardAppDraft -DefinitionId $script:definition.Id -Step 2 -Value @{ sqlVersion = '2022'; edition = 'Developer'; mediaPath = '\\fs\media'; updatePath = '\\fs\cu' } -Confirm:$false

        $null = Save-SqlWizardAppDraft -DefinitionId $script:definition.Id -Step 2 -Value @{ sqlVersion = '2022'; edition = 'Developer'; mediaPath = '\\fs\media'; updatePath = ' ' } -Confirm:$false

        $state = Get-SqlWizardAppDraft -DefinitionId $script:definition.Id
        $state.Answers.ContainsKey('updatePath') | Should -BeFalse
        $state.Answers.features | Should -Be @('Engine')
        $state.SqlVersion | Should -Be '2022'
    }

    It 'Drops an answer that no step offers any more, as toolsPath of an earlier version' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        # Plants the retired answer the way an earlier app version saved it.
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $script:data.ContosoAuthor; DefinitionId = $script:definition.Id } -ScriptBlock {
            param ($Context, $DefinitionId)
            $state = Get-SqlWizardDraftState -Context $Context -DefinitionId $DefinitionId
            $answers = $state.Answers
            $answers['toolsPath'] = '\\fs\tools'
            Set-SqlWizardDefinitionDraft -Context $Context -DefinitionId $DefinitionId -CurrentStep 8 -Answers @{ topology = $state.Topology; sqlVersion = $state.SqlVersion; nodes = @($state.Nodes); answers = $answers } -Confirm:$false
        }
        (Get-SqlWizardAppDraft -DefinitionId $script:definition.Id).Answers.ContainsKey('toolsPath') | Should -BeTrue

        $null = Save-SqlWizardAppDraft -DefinitionId $script:definition.Id -Step 2 -Value @{ sqlVersion = '2022'; edition = 'Developer'; mediaPath = '\\fs\media' } -Confirm:$false

        $state = Get-SqlWizardAppDraft -DefinitionId $script:definition.Id
        $state.Answers.ContainsKey('toolsPath') | Should -BeFalse
        $state.Answers.mediaPath | Should -Be '\\fs\media'
    }

    It 'Refuses a Reader of the customer' {
        $User = 'bob'
        $Roles = @('SqlWizard-User', 'Contoso-Reader')

        { Save-SqlWizardAppDraft -DefinitionId $script:definition.Id -Step 2 -Value @{ edition = 'Express' } -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
    }

    It 'Saves the profile choice of step 1, keeps it when another step is saved, and flags a profile that no longer exists' {
        $ids = InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $layer = @(Get-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId)[0]
            if (-not $layer) {
                $layer = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            }
            @{ Prod = (New-SqlWizardProfile -Context $Data.Admin -LayerId $layer.Id -Name "P$([guid]::NewGuid().ToString('N').Substring(0, 6))" -Confirm:$false).Id }
        }
        $stepOne = @{ topology = 'Standalone'; domain = 'contoso.com'; nodes = @(@{ ComputerName = 'SQL01'; MemoryGB = '16'; LogicalCores = '4' }) }

        $null = Save-SqlWizardAppDraft -DefinitionId $script:definition.Id -Step 1 -Value ($stepOne + @{ profiles = @($ids.Prod, '(none)') }) -Confirm:$false
        $null = Save-SqlWizardAppDraft -DefinitionId $script:definition.Id -Step 2 -Value @{ sqlVersion = '2022'; edition = 'Developer' } -Confirm:$false
        (Get-SqlWizardAppDraft -DefinitionId $script:definition.Id).ProfileIds | Should -Be @($ids.Prod)

        $result = Save-SqlWizardAppDraft -DefinitionId $script:definition.Id -Step 1 -Value ($stepOne + @{ profiles = @('removed-profile') }) -Confirm:$false
        $result.Valid | Should -BeFalse
        $result.Errors.Field | Should -Contain 'Profiles'
        (Get-SqlWizardAppDraft -DefinitionId $script:definition.Id).ProfileIds | Should -BeNullOrEmpty
    }

    It 'Keeps the own value of a setting the chosen profile sets, and checks the step with the profile''s value' {
        $prodId = InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $layer = @(Get-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId)[0]
            if (-not $layer) {
                $layer = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            }
            (New-SqlWizardProfile -Context $Data.Admin -LayerId $layer.Id -Name "P$([guid]::NewGuid().ToString('N').Substring(0, 6))" -Settings @{ tcpPort = 5000 } -Confirm:$false).Id
        }
        $null = Save-SqlWizardAppDraft -DefinitionId $script:definition.Id -Step 6 -Value @{ tcpPort = '1433' } -Confirm:$false
        $null = Save-SqlWizardAppDraft -DefinitionId $script:definition.Id -Step 1 -Value @{ topology = 'Standalone'; domain = 'contoso.com'; nodes = @(@{ ComputerName = 'SQL01' }); profiles = @($prodId) } -Confirm:$false

        # The read-only field sends the shown value, here an invalid one: it is neither stored nor checked.
        $result = Save-SqlWizardAppDraft -DefinitionId $script:definition.Id -Step 6 -Value @{ tcpPort = '99999'; openFirewall = $false } -Confirm:$false

        $result.Errors.Field | Should -Not -Contain 'tcpPort'
        $state = Get-SqlWizardAppDraft -DefinitionId $script:definition.Id
        $state.Answers['tcpPort'] | Should -Be 1433
        $state.Answers['openFirewall'] | Should -BeFalse
        $state.AppliedAnswers['tcpPort'] | Should -Be 5000
    }
}
