function Test-SqlWizardValue {
    <#
    .SYNOPSIS
        Checks one wizard value against the pattern of its kind and explains any problem.

    .DESCRIPTION
        Returns a message that explains why the value is not valid for its
        kind, or nothing when it is valid. Every kind rejects an empty value
        and control characters, so no value can break out of a generated data
        file. The patterns follow the plan's package content rules: NetBIOS
        computer names, definition and profile names, SQL Server instance names, UNC and
        local paths without parent segments, TCP ports, account and group
        names, secret reference names, collations (only those of the list
        Get-SqlWizardAppCollation returns), certificate
        thumbprints, and distinguished names of an OU or container.

    .PARAMETER Kind
        Kind of value, for example ComputerName or LocalPath. It selects the
        pattern and the message.

    .PARAMETER Value
        Value to check. TcpPort accepts a whole number or its digits as text;
        every other kind expects text.

    .EXAMPLE
        Test-SqlWizardValue -Kind ComputerName -Value 'SQL01'

        Returns nothing, because SQL01 is a valid NetBIOS computer name.

    .EXAMPLE
        Test-SqlWizardValue -Kind LocalPath -Value 'S:\Data\..\Windows'

        Returns a message, because the path contains a parent segment.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [ValidateSet(
            'CustomerName', 'DefinitionName', 'ProfileName', 'TeamName', 'ComputerName', 'InstanceName', 'DomainName',
            'UncPath', 'LocalPath', 'TcpPort', 'GmsaAccount', 'DomainUserAccount',
            'WindowsGroup', 'SecretName', 'Collation', 'Thumbprint', 'DistinguishedName'
        )]
        [string]
        $Kind,

        [Parameter(Mandatory)]
        [AllowNull()]
        [AllowEmptyString()]
        [System.Object]
        $Value
    )

    if ($null -eq $Value -or ($Value -is [string] -and $Value.Length -eq 0)) {
        return 'A value is required.'
    }

    if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
        return 'A single value is required.'
    }

    $text = [string]$Value
    if ($text -match '[\x00-\x1F\x7F]') {
        return 'Control characters such as line breaks are not allowed.'
    }

    $forbiddenAccountCharacters = '"/\\\[\]:;|=,+*?<>@'
    $netBiosDomain = '[A-Za-z0-9][A-Za-z0-9-]{0,14}'

    switch ($Kind) {
        'CustomerName' {
            if ($text -cnotmatch '^[A-Za-z0-9][A-Za-z0-9-]{0,31}$') {
                'Use 1 to 32 letters, digits, or hyphens, starting with a letter or digit. The name prefixes the customer''s PSU roles.'
            }
        }
        'DefinitionName' {
            if ($text -cnotmatch '^[A-Za-z0-9][A-Za-z0-9-]{0,62}$') {
                'Use 1 to 63 letters, digits, or hyphens, starting with a letter or digit.'
            }
        }
        'ProfileName' {
            if ($text -cnotmatch '^[A-Za-z0-9][A-Za-z0-9-]{0,31}$') {
                'Use 1 to 32 letters, digits, or hyphens, starting with a letter or digit.'
            }
        }
        'TeamName' {
            if ($text -cnotmatch '^[A-Za-z][A-Za-z0-9]{0,23}$') {
                'Use 1 to 24 letters or digits, starting with a letter. The name becomes part of a PSU role and of a script name.'
            }
        }
        'ComputerName' {
            if ($text -cnotmatch '^[A-Za-z0-9]([A-Za-z0-9-]{0,13}[A-Za-z0-9])?$') {
                'Use a NetBIOS name: 1 to 15 letters, digits, or hyphens, not starting or ending with a hyphen.'
            }
            elseif ($text -match '^[0-9]+$') {
                'A computer name cannot consist of digits only.'
            }
        }
        'InstanceName' {
            if ($text -cnotmatch '^[A-Za-z][A-Za-z0-9_]{0,15}$') {
                'Use 1 to 16 letters, digits, or underscores, starting with a letter. MSSQLSERVER is the default instance.'
            }
            elseif ($text -eq 'DEFAULT') {
                'DEFAULT is a reserved word; use MSSQLSERVER for the default instance.'
            }
        }
        'DomainName' {
            if ($text.Length -gt 253 -or $text -cnotmatch '^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+$') {
                'Use the fully qualified DNS name of the domain, for example contoso.com.'
            }
        }
        'DistinguishedName' {
            if ($text.Length -gt 512 -or $text -notmatch '^((OU|CN)=([^,\\=]|\\.)+,)+DC=[A-Za-z0-9-]+(,DC=[A-Za-z0-9-]+)*$') {
                'Use the distinguished name of an OU or container, for example OU=SQL,OU=Servers,DC=contoso,DC=com.'
            }
        }
        'UncPath' {
            if ($text.Length -gt 260 -or $text -cnotmatch '^\\\\[A-Za-z0-9][A-Za-z0-9.-]{0,252}(\\[^\\/:*?"<>|]+)+\\?$') {
                'Use a UNC path to a share, for example \\fileserver\media\SQL2022.'
            }
            elseif (($text.Substring(2) -split '\\') -contains '..' -or ($text.Substring(2) -split '\\') -contains '.') {
                'The path must not contain . or .. segments.'
            }
        }
        'LocalPath' {
            if ($text.Length -gt 200 -or $text -cnotmatch '^[C-Zc-z]:\\([^\\/:*?"<>|]+\\?)*$') {
                'Use a local path on a fixed drive, for example S:\MSSQL\Data.'
            }
            elseif (($text.Substring(3) -split '\\') | Where-Object -FilterScript { $_ -in '.', '..' -or $_ -match '[ .]$' }) {
                'The path must not contain . or .. segments or segments that end with a space or a dot.'
            }
        }
        'TcpPort' {
            $port = 0
            if (-not [int]::TryParse($text, [System.Globalization.NumberStyles]::None, [System.Globalization.CultureInfo]::InvariantCulture, [ref] $port) -or $port -lt 1024 -or $port -gt 65535) {
                'Use a TCP port from 1024 to 65535.'
            }
            elseif ($port -in 1434, 5985, 5986) {
                "Port $port is reserved for the SQL Server Browser or WinRM."
            }
        }
        'GmsaAccount' {
            if ($text -cnotmatch "^$netBiosDomain\\[A-Za-z0-9][A-Za-z0-9_-]{0,14}\`$$") {
                'Use DOMAIN\name$ with the NetBIOS domain name and up to 15 characters before the $.'
            }
        }
        'DomainUserAccount' {
            if ($text -cnotmatch "^$netBiosDomain\\[^$forbiddenAccountCharacters\s]{1,20}$" -or $text.EndsWith('$')) {
                'Use DOMAIN\user with the NetBIOS domain name and a user name of up to 20 characters. A name ending in $ is a gMSA.'
            }
        }
        'WindowsGroup' {
            if ($text -cnotmatch "^$netBiosDomain\\[^$forbiddenAccountCharacters\s]([^$forbiddenAccountCharacters]{0,62}[^$forbiddenAccountCharacters\s])?$") {
                'Use DOMAIN\group with the NetBIOS domain name and a group name of up to 64 characters.'
            }
        }
        'SecretName' {
            if ($text -cnotmatch '^[A-Za-z][A-Za-z0-9._-]{0,127}$') {
                'Use the name of a secret reference: 1 to 128 letters, digits, dots, underscores, or hyphens, starting with a letter. Never enter the secret itself.'
            }
        }
        'Collation' {
            if ($text -cnotmatch '^[A-Za-z][A-Za-z0-9_]{0,127}$') {
                'Use a SQL Server collation name, for example Latin1_General_CI_AS.'
            }
            else {
                # Only the collations SQL Server offers, so a profile cannot carry a name setup rejects (owner, 2026-12-23).
                $collations = @(Get-SqlWizardAppCollation)
                if ($text -cnotin $collations) {
                    $spelling = @($collations | Where-Object -FilterScript { $_ -eq $text } | Select-Object -First 1)
                    if ($spelling.Count -gt 0) {
                        "Write the collation as $($spelling[0])."
                    }
                    else {
                        "$text is not a SQL Server collation. Choose one from the list, for example Latin1_General_CI_AS."
                    }
                }
            }
        }
        'Thumbprint' {
            if ($text -cnotmatch '^[0-9A-Fa-f]{40}$') {
                'Use the 40 hexadecimal characters of the certificate thumbprint.'
            }
        }
    }
}
