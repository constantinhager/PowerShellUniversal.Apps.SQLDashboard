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

    It 'Reports a node whose memory leaves too little for Windows as a warning' {
        InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Context = $script:data.ContosoAuthor; Version = $script:version } -ScriptBlock {
            param ($Context, $Version)
            $document = @{ topology = $Version.Topology; sqlVersion = $Version.SqlVersion; answers = $Version.Answers + @{ maxMemoryMB = 31744 }; nodes = @($Version.Nodes | ForEach-Object -Process { @{ ComputerName = $_.ComputerName; MemoryGB = $_.MemoryGB; LogicalCores = $_.LogicalCores; Volumes = @($_.Volumes) } }) }
            Set-SqlWizardDefinitionDraft -Context $Context -DefinitionId $Version.DefinitionId -CurrentStep 10 -Answers $document -Confirm:$false
        }

        $review = Invoke-TestReview -Context $script:data.ContosoAuthor -DefinitionId $script:version.DefinitionId

        ($review.Checks | Where-Object -FilterScript { $_.Check -like '*memory left for Windows' }).Result | Should -Be 'Warning'
    }
}
