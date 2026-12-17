BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')

    function New-TestToolZip {
        param ([string]$Path, [string]$Folder)
        $source = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $null = New-Item -Path (Join-Path -Path $source -ChildPath $Folder) -ItemType Directory -Force
        Set-Content -LiteralPath (Join-Path -Path $source -ChildPath "$Folder\sp_WhoIsActive.sql") -Value 'SELECT 1;'
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [System.IO.Compression.ZipFile]::CreateFromDirectory($source, $Path)
        $Path
    }
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The bundled native SQLite library is the Windows x64 build.
Describe 'Save-SqlWizardAppToolArchive' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalDatabase = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:originalTools = Get-PSFConfigValue -FullName 'SqlInstallWizard.ToolArchive.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-savetools.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
        $script:upload = New-TestToolZip -Path (Join-Path -Path $TestDrive -ChildPath 'upload.zip') -Folder 'sp_whoisactive-master'
    }

    AfterAll {
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalDatabase
        Set-PSFConfig -FullName 'SqlInstallWizard.ToolArchive.Path' -Value $script:originalTools
    }

    BeforeEach {
        $script:folder = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        Set-PSFConfig -FullName 'SqlInstallWizard.ToolArchive.Path' -Value $script:folder
    }

    It 'Stores an uploaded archive for an administrator' {
        $User = 'admin'
        $Roles = @('Administrator')

        $archive = Save-SqlWizardAppToolArchive -Name 'WhoIsActive' -Path $script:upload -Confirm:$false

        $archive.Present | Should -BeTrue
        $archive.Sha256 | Should -Be (Get-FileHash -LiteralPath $script:upload).Hash
        Test-Path -LiteralPath (Join-Path -Path $script:folder -ChildPath 'WhoIsActive.zip') | Should -BeTrue
    }

    It 'Downloads the GitHub archive on the PSU host and removes the download' {
        $User = 'admin'
        $Roles = @('Administrator')
        $source = $script:upload
        Mock -ModuleName $script:moduleName -CommandName Invoke-WebRequest -MockWith { Copy-Item -LiteralPath $source -Destination $OutFile } -ParameterFilter { $Uri -eq 'https://github.com/amachanic/sp_whoisactive/archive/refs/heads/master.zip' }

        $archive = Save-SqlWizardAppToolArchive -Name 'WhoIsActive' -FromGitHub -Confirm:$false

        $archive.Present | Should -BeTrue
        Should -Invoke -ModuleName $script:moduleName -CommandName Invoke-WebRequest -Times 1 -Exactly
        @(Get-ChildItem -LiteralPath ([System.IO.Path]::GetTempPath()) -Filter 'SqlWizardTool-*.zip').Count | Should -Be 0
    }

    It 'Explains a failed download and stores nothing' {
        $User = 'admin'
        $Roles = @('Administrator')
        Mock -ModuleName $script:moduleName -CommandName Invoke-WebRequest -MockWith { throw 'No such host is known.' }

        { Save-SqlWizardAppToolArchive -Name 'FirstResponderKit' -FromGitHub -Confirm:$false } |
            Should -Throw -ExceptionType ([System.InvalidOperationException]) -ExpectedMessage '*could not download*No such host is known.*upload it here*'
        Test-Path -LiteralPath (Join-Path -Path $script:folder -ChildPath 'FirstResponderKit.zip') | Should -BeFalse
    }

    It 'Refuses a user without the Administrator role' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')

        { Save-SqlWizardAppToolArchive -Name 'WhoIsActive' -Path $script:upload -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        Test-Path -LiteralPath $script:folder | Should -BeFalse
    }
}
