BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    function New-TestCommentZip {
        param ([string]$Path, [string]$Comment)

        Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
        $zip = [System.IO.Compression.ZipFile]::Open($Path, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            $entry = $zip.CreateEntry('tool-main/install.sql')
            $writer = [System.IO.StreamWriter]::new($entry.Open())
            $writer.Write('SELECT 1;')
            $writer.Dispose()
        }
        finally {
            $zip.Dispose()
        }
        if ($Comment) {
            # As git archive does: the comment follows the end of central directory record, its length in the last two bytes of the record.
            $bytes = [System.Collections.Generic.List[byte]]::new([System.IO.File]::ReadAllBytes($Path))
            $commentBytes = [System.Text.Encoding]::ASCII.GetBytes($Comment)
            $lengthBytes = [System.BitConverter]::GetBytes([uint16]$commentBytes.Length)
            $bytes[$bytes.Count - 2] = $lengthBytes[0]
            $bytes[$bytes.Count - 1] = $lengthBytes[1]
            $bytes.AddRange($commentBytes)
            [System.IO.File]::WriteAllBytes($Path, $bytes.ToArray())
        }
        $Path
    }
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardZipComment' -Tag 'Unit' {
    It 'Returns the commit id GitHub stores as the archive comment' {
        $zip = New-TestCommentZip -Path (Join-Path -Path $TestDrive -ChildPath 'commented.zip') -Comment '94c281ae29c042330ccf71246090bc4267caae7c'

        InModuleScope -ModuleName $script:moduleName -Parameters @{ Zip = $zip } -ScriptBlock {
            param ($Zip)
            Get-SqlWizardZipComment -Path $Zip | Should -Be '94c281ae29c042330ccf71246090bc4267caae7c'
        }
    }

    It 'Returns nothing for an archive without a comment' {
        $zip = New-TestCommentZip -Path (Join-Path -Path $TestDrive -ChildPath 'plain.zip')

        InModuleScope -ModuleName $script:moduleName -Parameters @{ Zip = $zip } -ScriptBlock {
            param ($Zip)
            Get-SqlWizardZipComment -Path $Zip | Should -BeNullOrEmpty
        }
    }

    It 'Returns nothing for a file that is not a zip archive' {
        $file = Join-Path -Path $TestDrive -ChildPath 'text.zip'
        Set-Content -LiteralPath $file -Value 'not a zip archive' -NoNewline

        InModuleScope -ModuleName $script:moduleName -Parameters @{ File = $file } -ScriptBlock {
            param ($File)
            Get-SqlWizardZipComment -Path $File | Should -BeNullOrEmpty
        }
    }
}
