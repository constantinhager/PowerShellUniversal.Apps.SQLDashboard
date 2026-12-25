function Format-SqlWizardProfileSettingValue {
    <#
    .SYNOPSIS
        Shows a stored profile setting as text, for the profiles pages.

    .DESCRIPTION
        Turns a setting value into the text a settings table shows: a list
        joined with commas, $true and $false as Yes and No, an account as its
        type, name, and secret separated by bars, anything else as text.
        $null becomes an empty string.

    .PARAMETER Value
        The value the profile stores for the setting.

    .EXAMPLE
        Format-SqlWizardProfileSettingValue -Value @('LAB\SQL-Admins', 'LAB\DBA')

        Returns 'LAB\SQL-Admins, LAB\DBA'.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter()]
        [AllowNull()]
        [System.Object]
        $Value
    )

    if ($null -eq $Value) {
        return ''
    }
    if ($Value -is [bool]) {
        if ($Value) { return 'Yes' }
        return 'No'
    }
    if ($Value -is [System.Collections.IDictionary]) {
        return (@($Value['type'], $Value['name'], $Value['secretName']) | Where-Object -FilterScript { $_ }) -join ' | '
    }
    if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
        return @($Value) -join ', '
    }
    [string]$Value
}