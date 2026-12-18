function Get-SqlWizardAppSsmsVersion {
    <#
    .SYNOPSIS
        Returns the required SSMS version, for the Software page and wizard step 8.

    .DESCRIPTION
        Called from the app by a signed-in user; the user comes from the
        app's $User and $Roles. Returns the SSMS version an administrator
        requires, when and by whom it was set. The value holds no customer
        data, so every app user may read it.

        With -CheckMicrosoft it also reads the current version of the SSMS 22
        release channel from the PSU host (kept for an hour) and sets Status:
        Current when the required version is the current one or later, Newer
        when Microsoft has a newer one, NotSet when no version is required,
        and NotChecked when the PSU host got no answer (LatestError says
        why).

    .PARAMETER CheckMicrosoft
        Compares the required version with the current one of Microsoft's
        release channel, asked from the PSU host.

    .EXAMPLE
        Get-SqlWizardAppSsmsVersion -CheckMicrosoft

        Returns the required SSMS version and whether Microsoft has a newer one.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [switch]
        $CheckMicrosoft
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $requirement = Get-SqlWizardSoftwareRequirement -Context $context -Name 'SSMS'
    $result = [ordered]@{
        PSTypeName      = 'SqlWizard.AppSsmsVersion'
        RequiredVersion = if ($requirement) { $requirement.Version } else { $null }
        ChangedAt       = if ($requirement) { $requirement.ChangedAt } else { $null }
        ChangedBy       = if ($requirement) { $requirement.ChangedBy } else { $null }
        LatestVersion   = $null
        LatestError     = $null
        Status          = $null
    }
    if ($CheckMicrosoft) {
        $latest = Get-SqlWizardSsmsLatest
        $result.LatestVersion = $latest.Version
        $result.LatestError = $latest.Error
        $result.Status = if ($latest.Error) {
            'NotChecked'
        }
        elseif (-not $requirement) {
            'NotSet'
        }
        elseif ([version]$requirement.Version -ge [version]$latest.Version) {
            'Current'
        }
        else {
            'Newer'
        }
    }
    [pscustomobject]$result
}
