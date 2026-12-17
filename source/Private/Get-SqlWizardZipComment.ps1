function Get-SqlWizardZipComment {
    <#
    .SYNOPSIS
        Reads the comment of a zip archive.

    .DESCRIPTION
        Returns the archive comment that the end of central directory record
        holds, or nothing when the archive has none. GitHub builds a branch
        archive with git archive, which stores the commit id as this
        comment, so the comment tells which commit an archive holds. Only
        the end of the file is read.

    .PARAMETER Path
        Path of the zip archive whose comment is read.

    .EXAMPLE
        Get-SqlWizardZipComment -Path 'C:\ProgramData\SqlInstallWizard\tools\WhoIsActive.zip'

        Returns the commit id of the stored sp_WhoIsActive archive.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Path
    )

    # The record is 22 bytes plus a comment of at most 65535 bytes, at the end of the file.
    $stream = [System.IO.File]::OpenRead((Resolve-Path -LiteralPath $Path).ProviderPath)
    try {
        $tailLength = [int][math]::Min($stream.Length, 22 + 65535)
        $tail = [byte[]]::new($tailLength)
        $null = $stream.Seek(-$tailLength, [System.IO.SeekOrigin]::End)
        $read = 0
        while ($read -lt $tailLength) {
            $count = $stream.Read($tail, $read, $tailLength - $read)
            if ($count -eq 0) {
                break
            }
            $read += $count
        }
    }
    finally {
        $stream.Dispose()
    }

    for ($index = $tailLength - 22; $index -ge 0; $index--) {
        if ([System.BitConverter]::ToUInt32($tail, $index) -eq 0x06054b50) {
            $commentLength = [System.BitConverter]::ToUInt16($tail, $index + 20)
            if ($commentLength -gt 0 -and $index + 22 + $commentLength -le $tailLength) {
                return [System.Text.Encoding]::UTF8.GetString($tail, $index + 22, $commentLength)
            }
            return
        }
    }
}
