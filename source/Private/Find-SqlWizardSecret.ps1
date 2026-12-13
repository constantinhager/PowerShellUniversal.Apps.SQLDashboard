function Find-SqlWizardSecret {
    <#
    .SYNOPSIS
        Scans the text files of a package folder for secrets.

    .DESCRIPTION
        Checks every text file for private keys, quoted password
        assignments, passwords in connection strings, Azure storage account
        keys, AWS access keys, GitHub tokens, JSON web tokens, and
        ConvertTo-SecureString with -AsPlainText. Returns one finding per
        match with the file, the line number, and the rule, but never the
        matched text, so the scan result cannot leak the secret. Binary files
        are skipped. A package with a finding must not be generated (spec
        rule: generated packages contain no secrets).

    .PARAMETER Path
        Full path of the package folder.

    .EXAMPLE
        Find-SqlWizardSecret -Path $stagingPath

        Returns nothing when no file contains a secret.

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

    $rules = [ordered]@{
        PrivateKey               = '-----BEGIN (RSA |EC |DSA |OPENSSH |ENCRYPTED )?PRIVATE KEY-----'
        PasswordAssignment       = '(?i)\b(password|passwd|pwd)\b\s*[:=]\s*[''"][^''"\s]{4,}[''"]'
        ConnectionStringPassword = '(?i)\b(password|pwd)\s*=\s*[^;''"\s$]{4,}\s*;'
        AzureStorageKey          = '(?i)AccountKey\s*=\s*[A-Za-z0-9+/]{40,}={0,2}'
        AwsAccessKey             = '\bAKIA[0-9A-Z]{16}\b'
        GitHubToken              = '\bgh[pousr]_[A-Za-z0-9]{36,}\b'
        JsonWebToken             = '\beyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}'
        PlainTextSecureString    = '(?i)ConvertTo-SecureString\b[^\r\n]*-AsPlainText'
    }

    $rootPath = [System.IO.Path]::GetFullPath($Path).TrimEnd([System.IO.Path]::DirectorySeparatorChar)
    foreach ($file in Get-ChildItem -LiteralPath $rootPath -Recurse -File -Force) {
        $bytes = [System.IO.File]::ReadAllBytes($file.FullName)
        if ([System.Array]::IndexOf($bytes, [byte]0) -ge 0) {
            continue
        }

        $relativePath = $file.FullName.Substring($rootPath.Length + 1).Replace('\', '/')
        $lines = [System.Text.Encoding]::UTF8.GetString($bytes) -split "`r?`n"
        for ($index = 0; $index -lt $lines.Count; $index++) {
            foreach ($ruleName in $rules.Keys) {
                if ($lines[$index] -match $rules[$ruleName]) {
                    [pscustomobject]@{
                        PSTypeName = 'SqlWizard.SecretFinding'
                        File       = $relativePath
                        Line       = $index + 1
                        Rule       = $ruleName
                    }
                }
            }
        }
    }
}
