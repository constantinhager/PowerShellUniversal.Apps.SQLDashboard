BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    function New-TestToolZip {
        # Builds a zip whose top level holds the given folders, each with one file.
        param ([string]$Path, [string[]]$Folder)
        $source = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        foreach ($name in $Folder) {
            $null = New-Item -Path (Join-Path -Path $source -ChildPath $name) -ItemType Directory -Force
            Set-Content -LiteralPath (Join-Path -Path $source -ChildPath "$name\script.sql") -Value 'SELECT 1;'
        }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [System.IO.Compression.ZipFile]::CreateFromDirectory($source, $Path)
        $Path
    }
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Save-SqlWizardToolArchive' -Tag 'Unit' {
    It 'Stores a GitHub archive of <Name> under the tool name' -ForEach @(
        @{ Name = 'MaintenanceSolution'; Folder = 'sql-server-maintenance-solution-main' }
        @{ Name = 'WhoIsActive'; Folder = 'sp_whoisactive-master' }
        @{ Name = 'WhoIsActive'; Folder = 'amachanic-sp_whoisactive-459d2bc' }
        @{ Name = 'FirstResponderKit'; Folder = 'SQL-Server-First-Responder-Kit-main' }
        @{ Name = 'FirstResponderKit'; Folder = 'SQL-Server-First-Responder-Kit-20240222' }
    ) {
        $zip = New-TestToolZip -Path (Join-Path -Path $TestDrive -ChildPath "$([guid]::NewGuid().ToString('N')).zip") -Folder $Folder
        $store = Join-Path -Path $TestDrive -ChildPath "store-$Name"

        $archive = InModuleScope -ModuleName $script:moduleName -Parameters @{ Name = $Name; Zip = $zip; Folder = $store } -ScriptBlock {
            param ($Name, $Zip, $Folder)
            Save-SqlWizardToolArchive -Name $Name -SourcePath $Zip -Path $Folder -Confirm:$false
        }

        $archive.Present | Should -BeTrue
        $archive.FilePath | Should -Be (Join-Path -Path $store -ChildPath "$Name.zip")
        $archive.Sha256 | Should -Be (Get-FileHash -LiteralPath $zip).Hash
        Test-Path -LiteralPath $zip | Should -BeTrue
        @(Get-ChildItem -LiteralPath $store -Filter '*.tmp').Count | Should -Be 0
    }

    It 'Refuses <Case> and keeps the stored archive' -ForEach @(
        @{ Case = 'another tool''s archive'; Folder = @('SQL-Server-First-Responder-Kit-main'); Message = '*must hold one folder named *sp_whoisactive-* or WhoIsActive*it holds SQL-Server-First-Responder-Kit-main*' }
        @{ Case = 'an archive with two folders'; Folder = @('sp_whoisactive-master', 'extra'); Message = '*it holds extra, sp_whoisactive-master*' }
    ) {
        $store = Join-Path -Path $TestDrive -ChildPath "keep-$([guid]::NewGuid().ToString('N'))"
        $null = New-Item -Path $store -ItemType Directory -Force
        Set-Content -LiteralPath (Join-Path -Path $store -ChildPath 'WhoIsActive.zip') -Value 'stored' -NoNewline
        $zip = New-TestToolZip -Path (Join-Path -Path $TestDrive -ChildPath "$([guid]::NewGuid().ToString('N')).zip") -Folder $Folder

        {
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Zip = $zip; Folder = $store } -ScriptBlock {
                param ($Zip, $Folder)
                Save-SqlWizardToolArchive -Name 'WhoIsActive' -SourcePath $Zip -Path $Folder -Confirm:$false
            }
        } | Should -Throw -ExceptionType ([System.ArgumentException]) -ExpectedMessage $Message

        Get-Content -LiteralPath (Join-Path -Path $store -ChildPath 'WhoIsActive.zip') -Raw | Should -Be 'stored'
    }

    It 'Refuses a file that is not a zip archive' {
        $file = Join-Path -Path $TestDrive -ChildPath 'not-a-zip.zip'
        Set-Content -LiteralPath $file -Value 'text'

        {
            InModuleScope -ModuleName $script:moduleName -Parameters @{ File = $file; Folder = (Join-Path -Path $TestDrive -ChildPath 'store-text') } -ScriptBlock {
                param ($File, $Folder)
                Save-SqlWizardToolArchive -Name 'WhoIsActive' -SourcePath $File -Path $Folder -Confirm:$false
            }
        } | Should -Throw -ExceptionType ([System.ArgumentException]) -ExpectedMessage '*is not a zip archive*'
    }
}
