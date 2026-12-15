function Resolve-SqlWizardGroupClaim {
    <#
    .SYNOPSIS
        Turns an identity group into the claim value of a PSU role.

    .DESCRIPTION
        PSU assigns a role to a user whose claims contain the role's claim
        type and value. With the default claim type, the Windows group SID
        claim, a group given as DOMAIN\Group is translated to its SID, and a
        SID is used as it is. With any other claim type from the setting
        SqlInstallWizard.Role.ClaimType, for example the groups claim of an
        OpenID Connect provider, the value is used as entered. Throws when a
        group name cannot be found.

    .PARAMETER IdentityGroup
        Group as DOMAIN\Group or SID, or the claim value of another provider.

    .EXAMPLE
        Resolve-SqlWizardGroupClaim -IdentityGroup 'CONTOSO\SQL-Authors'

        Returns the claim type and the SID of the group.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateLength(1, 256)]
        [string]
        $IdentityGroup
    )

    $claimType = [string](Get-PSFConfigValue -FullName 'SqlInstallWizard.Role.ClaimType')
    $claimValue = $IdentityGroup.Trim()

    if ($claimType -eq 'http://schemas.microsoft.com/ws/2008/06/identity/claims/groupsid' -and $claimValue -notmatch '^S-1-\d+(-\d+)+$') {
        try {
            $claimValue = [System.Security.Principal.NTAccount]::new($claimValue).Translate([System.Security.Principal.SecurityIdentifier]).Value
        }
        catch {
            throw [System.ArgumentException]::new("The group '$IdentityGroup' was not found. Enter it as DOMAIN\Group or as its SID.")
        }
    }

    [pscustomobject]@{
        PSTypeName = 'SqlWizard.GroupClaim'
        ClaimType  = $claimType
        ClaimValue = $claimValue
    }
}
