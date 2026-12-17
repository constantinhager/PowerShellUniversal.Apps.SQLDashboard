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
}
