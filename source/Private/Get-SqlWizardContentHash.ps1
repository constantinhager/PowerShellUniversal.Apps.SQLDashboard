function Get-SqlWizardContentHash {
    <#
    .SYNOPSIS
        Computes the content hash that identifies a package (plan P10).

    .DESCRIPTION
        Lists every file of the package folder except manifest.json at the
        root as one line, "<relative path with /> <SHA-256 of the file
        bytes>", sorts the lines ordinally, joins them with LF, and returns
        the SHA-256 of that text with the lines. The hash depends only on file
        names and bytes, not on file times, the zip format, or the machine.

    .PARAMETER Path
        Full path of the package folder.

    .EXAMPLE
        (Get-SqlWizardContentHash -Path $stagingPath).ContentHash

        Returns the 64 hexadecimal characters of the package's content hash.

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

    $lineList = foreach ($file in Get-ChildItem -LiteralPath $rootPath -Recurse -File -Force) {
        $relativePath = $file.FullName.Substring($rootPath.Length + 1).Replace('\', '/')
        if ($relativePath -ceq 'manifest.json') {
            continue
        }
        '{0} {1}' -f $relativePath, (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
    }

    $lines = [string[]]@($lineList)
    [System.Array]::Sort($lines, [System.StringComparer]::Ordinal)

    $text = $lines -join "`n"
    [pscustomobject]@{
        PSTypeName  = 'SqlWizard.ContentHash'
        ContentHash = [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($text)))
        Lines       = $lines
    }
}
