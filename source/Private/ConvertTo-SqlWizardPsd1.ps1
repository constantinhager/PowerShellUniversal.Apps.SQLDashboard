function ConvertTo-SqlWizardPsd1 {
    <#
    .SYNOPSIS
        Renders data as deterministic PowerShell data file text.

    .DESCRIPTION
        Writes hashtables, ordered dictionaries, custom objects, arrays,
        strings, whole numbers, Boolean values, dates, and $null as .psd1 text
        that Import-PowerShellDataFile reads back to the same data. The output
        is deterministic: keys in ordinal sort order, arrays in their order,
        numbers and dates in the invariant culture, dates as ISO 8601 UTC,
        four spaces of indentation, and CRLF line endings. Strings are always
        single-quoted, and every single-quote character PowerShell accepts
        (', U+2018, U+2019, U+201A, U+201B) is doubled, so no value can end
        the string. Control characters, floating-point numbers, other types,
        keys that differ only in case, and nesting deeper than 32 levels are
        refused.

    .PARAMETER InputObject
        Data to render, usually a hashtable.

    .EXAMPLE
        ConvertTo-SqlWizardPsd1 -InputObject @{ ComputerName = 'SQL1'; Settings = @{ tcpPort = 1433 } }

        Returns the text of a data file with the keys ComputerName and Settings.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [AllowNull()]
        [System.Object]
        $InputObject
    )

    $invariant = [System.Globalization.CultureInfo]::InvariantCulture
    $newLine = "`r`n"

    $quote = {
        param ([string]$Text)
        if ($Text -match '[\x00-\x1F\x7F]') {
            throw [System.ArgumentException]::new('A value contains a control character, such as a line break, and cannot be written to a data file.')
        }
        "'" + [regex]::Replace($Text, "['\u2018\u2019\u201A\u201B]", { param ($match) $match.Value + $match.Value }) + "'"
    }

    $format = $null
    $format = {
        param ($Value, [int]$Depth)

        if ($Depth -gt 32) {
            throw [System.ArgumentException]::new('The data is nested deeper than 32 levels.')
        }

        $indent = '    ' * ($Depth + 1)
        $closingIndent = '    ' * $Depth

        if ($null -eq $Value) {
            return '$null'
        }
        if ($Value -is [bool]) {
            return $(if ($Value) { '$true' } else { '$false' })
        }
        if ($Value -is [int] -or $Value -is [long] -or $Value -is [int16] -or $Value -is [byte] -or
            $Value -is [sbyte] -or $Value -is [uint16] -or $Value -is [uint32] -or $Value -is [uint64]) {
            return ([System.IConvertible]$Value).ToString($invariant)
        }
        if ($Value -is [string] -or $Value -is [char]) {
            return & $quote ([string]$Value)
        }
        if ($Value -is [datetime]) {
            return & $quote ($Value.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffffffZ', $invariant))
        }

        if ($Value -is [System.Collections.IDictionary] -or $Value -is [System.Management.Automation.PSCustomObject]) {
            $entries = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::Ordinal)
            if ($Value -is [System.Collections.IDictionary]) {
                foreach ($key in $Value.Keys) {
                    $entries[[string]$key] = $Value[$key]
                }
            }
            else {
                foreach ($property in $Value.PSObject.Properties) {
                    $entries[$property.Name] = $property.Value
                }
            }

            # Data file hashtables ignore case, so keys that differ only in case would collide.
            $keys = [string[]]@($entries.Keys)
            $distinctKeys = [System.Collections.Generic.HashSet[string]]::new($keys, [System.StringComparer]::OrdinalIgnoreCase)
            if ($distinctKeys.Count -ne $keys.Count) {
                throw [System.ArgumentException]::new('The data has keys that differ only in case.')
            }
            if ($keys.Count -eq 0) {
                return '@{}'
            }
            [System.Array]::Sort($keys, [System.StringComparer]::Ordinal)

            $lines = foreach ($key in $keys) {
                $keyText = if ($key -cmatch '^[A-Za-z_][A-Za-z0-9_]*$') { $key } else { & $quote $key }
                $indent + $keyText + ' = ' + (& $format $entries[$key] ($Depth + 1))
            }
            return '@{' + $newLine + ($lines -join $newLine) + $newLine + $closingIndent + '}'
        }

        if ($Value -is [System.Collections.IEnumerable]) {
            $items = @($Value)
            if ($items.Count -eq 0) {
                return '@()'
            }
            $lines = foreach ($item in $items) {
                $indent + (& $format $item ($Depth + 1))
            }
            return '@(' + $newLine + ($lines -join $newLine) + $newLine + $closingIndent + ')'
        }

        throw [System.ArgumentException]::new("A value of type $($Value.GetType().FullName) cannot be written to a data file.")
    }

    (& $format $InputObject 0) + $newLine
}
