function Write-SqlWizardPackageFile {
    <#
    .SYNOPSIS
        Writes one text file into a package folder, refusing any path that leaves it.

    .DESCRIPTION
        Writes the content as UTF-8 without BOM with CRLF line endings to a
        path relative to the package root, creating folders as needed. The
        relative path must use forward slashes and must not be rooted or
        contain a backslash, a colon, or a .. segment, and the resolved path
        must lie inside the root (plan: package content rules). Returns the
        relative path.

    .PARAMETER Root
        Full path of the package folder.

    .PARAMETER RelativePath
        Path of the file inside the package, with forward slashes, for
        example Nodes/SQL1.psd1.

    .PARAMETER Content
        Text of the file. Line endings are normalized to CRLF.

    .EXAMPLE
        Write-SqlWizardPackageFile -Root $stagingPath -RelativePath 'Nodes/SQL1.psd1' -Content $text

        Writes the data file of node SQL1.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Root,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $RelativePath,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $Content
    )

    if ($RelativePath -match '[\\:]' -or $RelativePath -match '(^|/)\.\.(/|$)' -or $RelativePath.StartsWith('/') -or $RelativePath -match '[\x00-\x1F]') {
        throw [System.ArgumentException]::new("The package path '$RelativePath' is not allowed: use a relative path with forward slashes and no '..'.")
    }

    $rootPath = [System.IO.Path]::GetFullPath($Root).TrimEnd([System.IO.Path]::DirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
    $targetPath = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($rootPath, $RelativePath))
    if (-not $targetPath.StartsWith($rootPath, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw [System.ArgumentException]::new("The package path '$RelativePath' resolves outside the package folder.")
    }

    $null = New-Item -Path ([System.IO.Path]::GetDirectoryName($targetPath)) -ItemType Directory -Force
    $text = $Content.Replace("`r`n", "`n").Replace("`n", "`r`n")
    [System.IO.File]::WriteAllText($targetPath, $text, [System.Text.UTF8Encoding]::new($false))

    $RelativePath
}
