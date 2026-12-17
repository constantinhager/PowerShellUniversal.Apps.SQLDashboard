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
Describe 'Get-SqlWizardAppToolArchive' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalDatabase = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:originalTools = Get-PSFConfigValue -FullName 'SqlInstallWizard.ToolArchive.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-tools.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
        $script:folder = Join-Path -Path $TestDrive -ChildPath 'tools'
        $null = New-Item -Path $script:folder -ItemType Directory -Force
        Set-Content -LiteralPath (Join-Path -Path $script:folder -ChildPath 'MaintenanceSolution.zip') -Value 'archive'
        Set-PSFConfig -FullName 'SqlInstallWizard.ToolArchive.Path' -Value $script:folder
    }

    AfterAll {
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalDatabase
        Set-PSFConfig -FullName 'SqlInstallWizard.ToolArchive.Path' -Value $script:originalTools
    }

    It 'Lists the archive state for <Name>, as step 8 needs it' -ForEach @(
        @{ Name = 'an administrator'; User = 'admin'; Roles = @('Administrator') }
        @{ Name = 'an author'; User = 'alice'; Roles = @('SqlWizard-User', 'Contoso-Author') }
    ) {
        $archives = @(Get-SqlWizardAppToolArchive)

        $archives.Count | Should -Be 3
        ($archives | Where-Object -Property Name -EQ 'MaintenanceSolution').Present | Should -BeTrue
        ($archives | Where-Object -Property Name -EQ 'WhoIsActive').Present | Should -BeFalse
        (Get-SqlWizardAppToolArchive -Name 'WhoIsActive').Label | Should -Be 'sp_WhoIsActive'
    }

    It 'Tells whether GitHub has a newer version: <Case>' -ForEach @(
        @{ Case = 'the archive holds the head'; Present = $true; Commit = 'a' * 40; Status = 'Current'; Compare = $null }
        @{ Case = 'the branch moved on'; Present = $true; Commit = 'c' * 40; Status = 'Newer'; Compare = "https://github.com/amachanic/sp_whoisactive/compare/$('c' * 40)...$('a' * 40)" }
        @{ Case = 'the archive names no commit'; Present = $true; Commit = $null; Status = 'Unknown'; Compare = $null }
        @{ Case = 'there is no archive'; Present = $false; Commit = $null; Status = 'Missing'; Compare = $null }
    ) {
        $User = 'admin'
        $Roles = @('Administrator')
        Mock -ModuleName $script:moduleName -CommandName Get-SqlWizardToolArchive -MockWith {
            [pscustomobject]@{ Name = 'WhoIsActive'; Present = $Present; Commit = $Commit; Repository = 'amachanic/sp_whoisactive' }
        }.GetNewClosure()
        Mock -ModuleName $script:moduleName -CommandName Get-SqlWizardToolLatestCommit -MockWith {
            [pscustomobject]@{ Name = 'WhoIsActive'; Sha = 'a' * 40; Date = [datetime]::new(2026, 12, 8, 0, 0, 0, [System.DateTimeKind]::Utc); Error = $null }
        }

        $archive = Get-SqlWizardAppToolArchive -Name 'WhoIsActive' -CheckGitHub

        $archive.GitHubStatus | Should -Be $Status
        $archive.LatestCommit | Should -Be ('a' * 40)
        $archive.LatestDate.Day | Should -Be 8
        $archive.CompareUrl | Should -Be $Compare
    }

    It 'Asks GitHub once when the PSU host gets no answer, and marks every tool not checked' {
        $User = 'admin'
        $Roles = @('Administrator')
        Mock -ModuleName $script:moduleName -CommandName Get-SqlWizardToolLatestCommit -MockWith {
            [pscustomobject]@{ Name = $Name; Sha = $null; Date = $null; Error = 'The PSU host could not ask GitHub: timeout' }
        }

        $archives = @(Get-SqlWizardAppToolArchive -CheckGitHub)

        $archives.Count | Should -Be 3
        $archives.GitHubStatus | Sort-Object -Unique | Should -Be 'NotChecked'
        $archives[2].GitHubError | Should -Be 'The PSU host could not ask GitHub: timeout'
        Should -Invoke -ModuleName $script:moduleName -CommandName Get-SqlWizardToolLatestCommit -Times 1 -Exactly
    }

    It 'Does not ask GitHub without -CheckGitHub' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        Mock -ModuleName $script:moduleName -CommandName Get-SqlWizardToolLatestCommit

        $archive = Get-SqlWizardAppToolArchive -Name 'MaintenanceSolution'

        $archive.PSObject.Properties.Name | Should -Not -Contain 'GitHubStatus'
        Should -Invoke -ModuleName $script:moduleName -CommandName Get-SqlWizardToolLatestCommit -Times 0 -Exactly
    }
}
