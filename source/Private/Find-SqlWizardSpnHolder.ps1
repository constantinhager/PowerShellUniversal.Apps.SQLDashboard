function Find-SqlWizardSpnHolder {
    <#
    .SYNOPSIS
        Returns the sAMAccountName of every AD account that holds a service principal name.

    .DESCRIPTION
        Searches the domain over LDAP as the PSU service account. Any domain
        account, also the computer account of the PSU host, may read
        servicePrincipalName, so the search needs no extra rights. Throws
        when the domain cannot be reached.

    .PARAMETER Domain
        DNS domain to search, for example contoso.com; the search binds to a domain controller of it.

    .PARAMETER Spn
        Service principal name to look for.

    .EXAMPLE
        Find-SqlWizardSpnHolder -Domain 'contoso.com' -Spn 'MSSQLSvc/SQL01.contoso.com:1433'

        Returns for example SQL01$ when the computer account holds the SPN.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [string]
        $Domain,

        [Parameter(Mandatory)]
        [string]
        $Spn
    )

    # RFC 4515: escape the characters an LDAP filter value must not hold literally.
    $value = $Spn -replace '\\', '\5c' -replace '\*', '\2a' -replace '\(', '\28' -replace '\)', '\29'
    $root = [System.DirectoryServices.DirectoryEntry]::new("LDAP://$Domain")
    $searcher = [System.DirectoryServices.DirectorySearcher]::new($root, "(servicePrincipalName=$value)", [string[]]@('sAMAccountName'))
    try {
        foreach ($entry in $searcher.FindAll()) {
            [string]$entry.Properties['samaccountname'][0]
        }
    }
    finally {
        $searcher.Dispose()
        $root.Dispose()
    }
}
