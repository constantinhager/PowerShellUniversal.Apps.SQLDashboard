function ConvertTo-SqlWizardProfileSettingValue {
    <#
    .SYNOPSIS
        Converts the input of one profile setting into the value a profile stores.

    .DESCRIPTION
        Takes what the profiles page read from the input of one setting and
        returns the value in the form the wizard stores the answer of the
        same name: trimmed text, a whole number, $true or $false, a list of
        text, or an account record with type, name, and secretName. Empty
        input returns $null, which removes the setting from the profile. A
        number that cannot be read stays text, so the profile check reports
        it instead of losing the input. Lists accept an array or text
        separated by commas or lines. Inherit, the editor's third choice
        for a yes-or-no setting, returns $null. For a list of fixed choices
        the entry (none) returns an empty list: the profile then sets "none"
        instead of inheriting.

    .PARAMETER Name
        Name of the setting, one of Get-SqlWizardAnswerName.

    .PARAMETER Value
        Raw input: text, a Boolean, an array, or for an account a dictionary
        with type, name, and secretName.

    .EXAMPLE
        ConvertTo-SqlWizardProfileSettingValue -Name 'maxDop' -Value ' 8 '

        Returns the number 8.

    .OUTPUTS
        System.String, System.Int32, System.Boolean, System.String[], or System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([string], [int], [long], [bool], [string[]], [System.Object[]], [hashtable])]
    param (
        [Parameter(Mandatory)]
        [string]
        $Name,

        [Parameter()]
        [AllowNull()]
        [System.Object]
        $Value
    )

    $setting = Get-SqlWizardProfileSettingCatalog -Name $Name
    if (-not $setting) {
        throw [System.ArgumentException]::new("A profile cannot set '$Name': it is not an answer of the wizard.")
    }

    $toText = {
        param ($InputValue)
        if ($null -eq $InputValue) {
            return $null
        }
        $text = ([string]$InputValue).Trim()
        if ($text.Length -eq 0) { $null } else { $text }
    }

    switch ($setting.Kind) {
        'Integer' {
            if ($Value -is [int] -or $Value -is [long]) {
                return $Value
            }
            $text = & $toText $Value
            if ($null -eq $text) {
                return $null
            }
            $number = 0
            if ([int]::TryParse($text, [System.Globalization.NumberStyles]::Integer, [cultureinfo]::InvariantCulture, [ref]$number)) {
                return $number
            }
            return $text
        }
        'Boolean' {
            if ($null -eq $Value -or $Value -is [bool]) {
                return $Value
            }
            $text = & $toText $Value
            if ($null -eq $text) {
                return $null
            }
            if ($text -eq 'inherit') {
                return $null
            }
            if ($text -in 'true', 'yes', '1') {
                return $true
            }
            if ($text -in 'false', 'no', '0') {
                return $false
            }
            return $text
        }
        { $_ -in 'List', 'ChoiceList' } {
            $items = if ($Value -is [string]) { $Value -split '[,\r\n]+' } else { @($Value) }
            [string[]]$list = @($items | ForEach-Object -Process { & $toText $_ } | Where-Object -FilterScript { $null -ne $_ })
            if ($setting.Kind -eq 'ChoiceList' -and $list -contains '(none)') {
                return , [string[]]@()
            }
            if ($list.Count -eq 0) {
                return $null
            }
            # The comma keeps a list of one a list.
            return , $list
        }
        'Account' {
            if ($Value -isnot [System.Collections.IDictionary]) {
                return $null
            }
            $type = & $toText $Value['type']
            if ($null -eq $type) {
                return $null
            }
            # As in step 4: a virtual account has no name, and only a domain user has a password secret.
            $account = @{ type = $type }
            $fields = switch -CaseSensitive ($type) {
                'Virtual' { @() }
                'DomainUser' { @('name', 'secretName') }
                default { @('name') }
            }
            foreach ($field in $fields) {
                $fieldValue = & $toText $Value[$field]
                if ($null -ne $fieldValue) {
                    $account[$field] = $fieldValue
                }
            }
            return $account
        }
        default {
            return (& $toText $Value)
        }
    }
}