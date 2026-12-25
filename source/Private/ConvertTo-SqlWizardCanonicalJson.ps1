function ConvertTo-SqlWizardCanonicalJson {
    <#
    .SYNOPSIS
        Writes a setting value as compact JSON with sorted keys.

    .DESCRIPTION
        Turns a setting value into compact JSON whose dictionary keys are
        sorted at every level, so two values compare equal as text whatever
        the order of their keys, for example two service accounts. A null
        value gives an empty string. The policy check compares a locked value
        this way, and the wizard uses it to tell an own value that merely
        repeats a profile value from one that differs.

    .PARAMETER Value
        The value: text, a number, a Boolean, a list, or a dictionary.

    .EXAMPLE
        (ConvertTo-SqlWizardCanonicalJson -Value @{ name = 'a'; type = 'Gmsa' }) -eq (ConvertTo-SqlWizardCanonicalJson -Value ([ordered]@{ type = 'Gmsa'; name = 'a' }))

        Returns True.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([System.String])]
    param (
        [Parameter(Mandatory)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [System.Object]
        $Value
    )

    $sort = $null
    $sort = {
        param ($Item)
        if ($Item -is [System.Collections.IDictionary]) {
            $sorted = [ordered]@{}
            foreach ($key in @($Item.Keys | Sort-Object)) {
                $sorted[[string]$key] = & $sort $Item[$key]
            }
            return $sorted
        }
        if ($Item -is [System.Collections.IEnumerable] -and $Item -isnot [string]) {
            return , @(foreach ($element in $Item) { & $sort $element })
        }
        $Item
    }
    if ($null -eq $Value) {
        return ''
    }
    ConvertTo-Json -InputObject (& $sort $Value) -Depth 16 -Compress
}
