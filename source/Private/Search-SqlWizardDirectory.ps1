function Search-SqlWizardDirectory {
    <#
    .SYNOPSIS
        Searches Active Directory over LDAP for the direct verification channel.

    .DESCRIPTION
        Phase 2 plan P23: the direct channel reads AD with
        System.DirectoryServices, like Find-SqlWizardSpnHolder, and not with
        the ActiveDirectory module, whose web service client
        (System.ServiceModel.NetTcp) the PSU host does not load. Read-only,
        as the account PSU runs as. With -RootDse it returns the domain's
        RootDSE (dnsHostName, defaultNamingContext, and the DNS name of the
        domain); otherwise one record per entry with DistinguishedName and
        each property as an array.

    .PARAMETER Domain
        DNS name of the domain to ask; the PSU host's own domain when empty.

    .PARAMETER Filter
        LDAP filter, with values already escaped by the caller (RFC 4515).

    .PARAMETER Property
        Attributes to return next to the distinguished name of each entry.

    .PARAMETER SizeLimit
        Most entries to return; 0 returns all of them.

    .PARAMETER RootDse
        Returns the RootDSE of the domain instead of searching it.

    .EXAMPLE
        Search-SqlWizardDirectory -Domain 'contoso.com' -Filter '(sAMAccountName=sqlerp01$)' -Property 'objectSid'

        Returns the entry of sqlerp01$ with its DistinguishedName and objectSid.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(DefaultParameterSetName = 'Search')]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [AllowEmptyString()]
        [string]
        $Domain = '',

        [Parameter(Mandatory, ParameterSetName = 'Search')]
        [ValidateNotNullOrEmpty()]
        [string]
        $Filter,

        [Parameter(ParameterSetName = 'Search')]
        [string[]]
        $Property = @(),

        [Parameter(ParameterSetName = 'Search')]
        [int]
        $SizeLimit = 0,

        [Parameter(Mandatory, ParameterSetName = 'RootDse')]
        [switch]
        $RootDse
    )

    $prefix = if ($Domain) { "LDAP://$Domain/" } else { 'LDAP://' }
    if ($RootDse) {
        $entry = [System.DirectoryServices.DirectoryEntry]::new("${prefix}RootDSE")
        try {
            $namingContext = [string]@($entry.Properties['defaultNamingContext'])[0]
            return [pscustomobject]@{
                PSTypeName           = 'SqlWizard.DirectoryRoot'
                DnsHostName          = [string]@($entry.Properties['dnsHostName'])[0]
                DefaultNamingContext = $namingContext
                DomainName           = (@($namingContext -split ',' | Where-Object -FilterScript { $_ -like 'DC=*' } | ForEach-Object -Process { $_.Substring(3) }) -join '.')
            }
        }
        finally {
            $entry.Dispose()
        }
    }

    $root = if ($Domain) { [System.DirectoryServices.DirectoryEntry]::new("LDAP://$Domain") } else { [System.DirectoryServices.DirectoryEntry]::new() }
    $searcher = [System.DirectoryServices.DirectorySearcher]::new($root, $Filter, [string[]](@($Property) + 'distinguishedName'))
    $searcher.PageSize = 500
    if ($SizeLimit -gt 0) {
        $searcher.SizeLimit = $SizeLimit
    }
    try {
        foreach ($found in $searcher.FindAll()) {
            $record = [ordered]@{ DistinguishedName = [string]@($found.Properties['distinguishedname'])[0] }
            foreach ($name in $Property) {
                $record[$name] = [object[]]@($found.Properties[$name.ToLowerInvariant()])
            }
            [pscustomobject]$record
        }
    }
    finally {
        $searcher.Dispose()
        $root.Dispose()
    }
}
