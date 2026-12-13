function Test-SqlWizardPackageSyntax {
    <#
    .SYNOPSIS
        Parses every script, data, and JSON file of a package folder.

    .DESCRIPTION
        Parses .ps1, .psm1, and .psd1 files with the PowerShell parser, reads
        every .psd1 with Import-PowerShellDataFile, which also refuses code in
        a data file, and reads every .json file with ConvertFrom-Json. Returns
        one finding per file that fails, or nothing when every file is valid.

    .PARAMETER Path
        Full path of the package folder.

    .EXAMPLE
        Test-SqlWizardPackageSyntax -Path $stagingPath

        Returns nothing when every rendered file parses.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Path
    )

    $rootPath = [System.IO.Path]::GetFullPath($Path).TrimEnd([System.IO.Path]::DirectorySeparatorChar)
    foreach ($file in Get-ChildItem -LiteralPath $rootPath -Recurse -File -Force) {
        $relativePath = $file.FullName.Substring($rootPath.Length + 1).Replace('\', '/')
        $messages = [System.Collections.Generic.List[string]]::new()

        if ($file.Extension -in '.ps1', '.psm1', '.psd1') {
            $parseErrors = $null
            $null = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref] $null, [ref] $parseErrors)
            foreach ($parseError in $parseErrors) {
                $messages.Add("Line $($parseError.Extent.StartLineNumber): $($parseError.Message)")
            }
        }

        if ($file.Extension -eq '.psd1' -and $messages.Count -eq 0) {
            try {
                $null = Import-PowerShellDataFile -LiteralPath $file.FullName -ErrorAction Stop
            }
            catch {
                $messages.Add($_.Exception.Message)
            }
        }

        if ($file.Extension -eq '.json') {
            try {
                $null = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json -ErrorAction Stop
            }
            catch {
                $messages.Add($_.Exception.Message)
            }
        }

        foreach ($message in $messages) {
            [pscustomobject]@{
                PSTypeName = 'SqlWizard.SyntaxFinding'
                File       = $relativePath
                Message    = $message
            }
        }
    }
}
