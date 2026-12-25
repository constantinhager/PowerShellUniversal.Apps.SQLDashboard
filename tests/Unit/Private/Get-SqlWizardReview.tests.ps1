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
Describe 'Get-SqlWizardReview' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'review.db')
        $script:version = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'Review'

        function Invoke-TestReview {
            param ($Context, [string]$DefinitionId)
            InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Context = $Context; DefinitionId = $DefinitionId } -ScriptBlock {
                param ($Context, $DefinitionId)
                Get-SqlWizardReview -Context $Context -DefinitionId $DefinitionId
            }
        }
    }

    It 'Passes a saved version without changes and does not offer to save it again' {
        $review = Invoke-TestReview -Context $script:data.ContosoAuthor -DefinitionId $script:version.DefinitionId

        $review.Errors.Count | Should -Be 0
        $review.Checks.Result | Should -Not -Contain 'Failed'
        $review.Configurations[0].Origin['maxMemoryMB'] | Should -Be 'Computed'
        $review.Changes.Count | Should -Be 0
        $review.CanSave | Should -BeFalse
    }

    It 'Lists the change of a draft and offers saving to an author only' {
        InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Context = $script:data.ContosoAuthor; Version = $script:version } -ScriptBlock {
            param ($Context, $Version)
            $document = @{ topology = $Version.Topology; sqlVersion = $Version.SqlVersion; answers = $Version.Answers + @{ maxDop = 4 }; nodes = @($Version.Nodes | ForEach-Object -Process { @{ ComputerName = $_.ComputerName; MemoryGB = $_.MemoryGB; LogicalCores = $_.LogicalCores; Volumes = @($_.Volumes) } }) }
            Set-SqlWizardDefinitionDraft -Context $Context -DefinitionId $Version.DefinitionId -CurrentStep 10 -Answers $document -Confirm:$false
        }

        $review = Invoke-TestReview -Context $script:data.ContosoAuthor -DefinitionId $script:version.DefinitionId
        $readerReview = Invoke-TestReview -Context $script:data.ContosoReader -DefinitionId $script:version.DefinitionId

        $review.Changes | Should -Be '+ maxDop 4'
        $review.ChangeDetails.Count | Should -Be 1
        $review.ChangeDetails[0].Kind | Should -Be 'Added'
        $review.ChangeDetails[0].Label | Should -Be 'Max degree of parallelism'
        $review.ChangeDetails[0].After | Should -Be '4'
        $review.LatestSavedAt | Should -Not -BeNullOrEmpty
        $review.CanSave | Should -BeTrue
        $readerReview.CanSave | Should -BeFalse
    }

    It 'Lists a broken rule of a chosen profile and does not offer to save' {
        $policyVersion = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'RevPol'
        $definitionId = InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Data = $script:data; Version = $policyVersion } -ScriptBlock {
            param ($Data, $Version)
            $version = $Version
            $layer = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $layer.Id -Name 'Prod' -Confirm:$false
            $null = Set-SqlWizardProfile -Context $Data.Admin -Id $prod.Id -Policy @(@{ setting = 'authenticationMode'; type = 'Forbidden'; values = @('Mixed') }) -Confirm:$false
            $answers = @{} + $version.Answers
            $answers['authenticationMode'] = 'Mixed'
            $answers['saSecretName'] = 'sql-sa'
            $document = @{ topology = $version.Topology; sqlVersion = $version.SqlVersion; answers = $answers; profiles = @($prod.Id); nodes = @($version.Nodes | ForEach-Object -Process { @{ ComputerName = $_.ComputerName; MemoryGB = $_.MemoryGB; LogicalCores = $_.LogicalCores; Volumes = @($_.Volumes) } }) }
            Set-SqlWizardDefinitionDraft -Context $Data.ContosoAuthor -DefinitionId $version.DefinitionId -CurrentStep 10 -Answers $document -Confirm:$false
            $version.DefinitionId
        }

        $review = Invoke-TestReview -Context $script:data.ContosoAuthor -DefinitionId $definitionId

        $review.Violations.Count | Should -BeGreaterThan 0
        $review.Violations[0].Setting | Should -Be 'authenticationMode'
        $review.Violations[0].RuleOrigin | Should -Be 'Environment Prod'
        $review.Violations[0].ValueOrigin | Should -Be 'Definition'
        ($review.Checks | Where-Object -Property Check -EQ 'Policies of the baseline and the chosen profiles').Result | Should -Be 'Failed'
        $review.CanSave | Should -BeFalse
    }

    It 'Reports a node whose memory leaves too little for Windows as a warning' {
        InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Context = $script:data.ContosoAuthor; Version = $script:version } -ScriptBlock {
            param ($Context, $Version)
            $document = @{ topology = $Version.Topology; sqlVersion = $Version.SqlVersion; answers = $Version.Answers + @{ maxMemoryMB = 31744 }; nodes = @($Version.Nodes | ForEach-Object -Process { @{ ComputerName = $_.ComputerName; MemoryGB = $_.MemoryGB; LogicalCores = $_.LogicalCores; Volumes = @($_.Volumes) } }) }
            Set-SqlWizardDefinitionDraft -Context $Context -DefinitionId $Version.DefinitionId -CurrentStep 10 -Answers $document -Confirm:$false
        }

        $review = Invoke-TestReview -Context $script:data.ContosoAuthor -DefinitionId $script:version.DefinitionId

        ($review.Checks | Where-Object -FilterScript { $_.Check -like '*memory left for Windows' }).Result | Should -Be 'Warning'
    }

    It 'Lists a stored open request that the draft no longer has as Dropped (WP15)' {
        $teamId = InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            (New-SqlWizardOwnerTeam -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'AD' -Confirm:$false).Id
        }
        $null = New-SqlWizardTestRequest -Context $script:data.Admin -CustomerId $script:data.ContosoId -OwnerTeamId $teamId -Version $script:version -Title 'Create the gMSA sqlold$'

        $review = Invoke-TestReview -Context $script:data.ContosoReader -DefinitionId $script:version.DefinitionId

        @($review.RequestStatus).Count | Should -Be 1
        $review.RequestStatus[0].Change | Should -BeExactly 'Dropped'
        $review.RequestStatus[0].Status | Should -BeExactly 'Sent'
    }
}
