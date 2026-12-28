function ConvertTo-SqlWizardSsmsVersion {
    <#
    .SYNOPSIS
        Checks a required SSMS version and returns it trimmed.

    .DESCRIPTION
        Accepts a version as Microsoft displays it, such as 22.13.2, with two
        to four parts, and refuses any other major version than 22, the one
        the package installs. Used for the global required version and for a
        customer's own version, so both refuse the same input.

    .PARAMETER Version
        The version text to check, as typed on the Software page or passed to
        a command; spaces around it are removed.

    .EXAMPLE
        ConvertTo-SqlWizardSsmsVersion -Version ' 22.13.2 '

        Returns '22.13.2'.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([System.String])]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $Version
    )

    $text = $Version.Trim()
    $parsed = $null
    if ($text -notmatch '^\d{1,3}(\.\d{1,5}){1,3}$' -or -not [version]::TryParse($text, [ref]$parsed)) {
        throw [System.ArgumentException]::new("'$Version' is not a version such as 22.13.2.")
    }
    if ($parsed.Major -ne 22) {
        throw [System.ArgumentException]::new("The package installs SSMS 22; $text is another major version.")
    }
    $text
}
