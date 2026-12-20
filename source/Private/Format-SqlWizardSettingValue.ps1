function Format-SqlWizardSettingValue {
    <#
    .SYNOPSIS
        Returns the text step 10 shows for the value of one setting.

    .DESCRIPTION
        Turns a merged setting value into words a reader of the review page
        understands, instead of raw JSON: service accounts by kind and name,
        lists joined with commas, features and optional tools by their full
        names, true and false as Yes and No, memory and file sizes with MB,
        and a missing value as computed at run time. Values the function
        does not know are shown as text, lists joined with commas, and other
        objects as compact JSON as a last resort.

    .PARAMETER Name
        Name of the setting, for example engineAccount or maxMemoryMB.

    .PARAMETER Value
        Value of the setting after the merge; may be $null.

    .EXAMPLE
        Format-SqlWizardSettingValue -Name 'engineAccount' -Value @{ type = 'Gmsa'; name = 'CONTOSO\sqlsvc$' }

        Returns "gMSA CONTOSO\sqlsvc$".

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Name,

        [Parameter()]
        [AllowNull()]
        [System.Object]
        $Value
    )

    $itemNames = @{
        Engine              = 'Database Engine'
        Replication         = 'Replication'
        FullText            = 'Full-Text Search'
        MaintenanceSolution = 'Ola Hallengren maintenance solution'
        WhoIsActive         = 'sp_WhoIsActive'
        FirstResponderKit   = 'First Responder Kit'
    }

    if ($null -eq $Value) {
        return 'computed at run time'
    }

    # A value from the pipeline comes wrapped in a PSObject, which -is [pscustomobject] would take for a dictionary.
    if ($Value.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject]) {
        $Value = $Value.PSObject.BaseObject
    }

    if ($Value -is [bool]) {
        return $(if ($Value) { 'Yes' } else { 'No' })
    }

    if ($Name -cin 'engineAccount', 'agentAccount' -and $Value -is [System.Collections.IDictionary]) {
        $accountName = [string]$Value['name']
        switch ([string]$Value['type']) {
            'Virtual' { return 'Virtual account' }
            'Gmsa' { return "gMSA $accountName".Trim() }
            'DomainUser' {
                $text = "Domain user $accountName".Trim()
                if ($Value['secretName']) {
                    $text += ", password from secret $($Value['secretName'])"
                }
                return $text
            }
        }
    }

    if ($Value -is [System.Collections.IDictionary] -or $Value -is [pscustomobject]) {
        return (ConvertTo-Json -InputObject $Value -Depth 8 -Compress)
    }

    if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
        $items = @($Value | Where-Object -FilterScript { $null -ne $_ -and "$_" -ne '' } | ForEach-Object -Process {
                $item = [string]$_
                if ($itemNames.ContainsKey($item)) { $itemNames[$item] } else { $item }
            })
        if ($items.Count -eq 0) {
            return 'none'
        }
        return ($items -join ', ')
    }

    $text = [string]$Value
    switch -CaseSensitive ($Name) {
        { $_ -in 'maxMemoryMB', 'tempDbFileSizeMB' } { return "$text MB" }
        'instanceName' { if ($text -eq 'MSSQLSERVER') { return 'MSSQLSERVER (default instance)' } }
        'authenticationMode' {
            switch ($text) {
                'Windows' { return 'Windows authentication' }
                'Mixed' { return 'Mixed mode (Windows and SQL Server logins)' }
            }
        }
        'mediaMode' {
            switch ($text) {
                'Copy' { return 'Copy to each node' }
                'CredSSP' { return 'Read from the share over CredSSP' }
            }
        }
    }
    return $text
}
