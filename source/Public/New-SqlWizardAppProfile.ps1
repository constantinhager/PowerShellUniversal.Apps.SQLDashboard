function New-SqlWizardAppProfile {
    <#
    .SYNOPSIS
        Adds a profile to a profile layer, for the profiles page.

    .DESCRIPTION
        Called from Customer > Profiles; the user comes from the app's $User
        and $Roles, never from a parameter. Adds a profile without settings,
        such as Prod in the layer Environment or ERP in the layer Application
        (phase 2 plan P33); the page opens its editor afterwards. Needs the
        customer's Admin role or the PSU role Administrator (plan P30).

    .PARAMETER LayerId
        ID of the profile layer that gets the profile.

    .PARAMETER Name
        Name of the profile: 1 to 32 letters, digits, or hyphens, for example
        Prod or ERP.

    .EXAMPLE
        New-SqlWizardAppProfile -LayerId $layer.Id -Name 'Prod'

        Adds the profile Prod to the layer.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [string]
        $LayerId,

        [Parameter(Mandatory)]
        [string]
        $Name
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $PSCmdlet.ShouldProcess($Name.Trim(), 'Add profile')) {
        return
    }
    New-SqlWizardProfile -Context $context -LayerId $LayerId -Name $Name.Trim() -Confirm:$false
}
