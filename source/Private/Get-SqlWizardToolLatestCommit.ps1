function Get-SqlWizardToolLatestCommit {
    <#
    .SYNOPSIS
        Asks GitHub for the newest commit of an optional tool's branch.

    .DESCRIPTION
        Returns the commit id and date of the head of the branch the Tool
        archives page downloads, or the reason GitHub gave no answer. The
        GitHub API serves 60 unauthenticated requests an hour per address,
        so an answer is kept for an hour and a failure for ten minutes; the
        page then asks again.

    .PARAMETER Name
        Name of the tool, for example WhoIsActive, whose branch is checked.

    .PARAMETER Force
        Asks GitHub even when a kept answer is still valid.

    .EXAMPLE
        Get-SqlWizardToolLatestCommit -Name FirstResponderKit

        Returns the newest commit of the main branch of the First Responder
        Kit.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateSet('MaintenanceSolution', 'WhoIsActive', 'FirstResponderKit')]
        [string]
        $Name,

        [Parameter()]
        [switch]
        $Force
    )

    if ($null -eq $script:SqlWizardToolLatestCommit) {
        $script:SqlWizardToolLatestCommit = @{}
    }
    $kept = $script:SqlWizardToolLatestCommit[$Name]
    if (-not $Force -and $kept -and $kept.ValidUntil -gt [datetime]::UtcNow) {
        return $kept.Result
    }

    $tool = Get-SqlWizardToolCatalog -Name $Name
    $uri = "https://api.github.com/repos/$($tool.Repository)/commits/$($tool.Branch)"
    try {
        $commit = Invoke-RestMethod -Uri $uri -Headers @{ Accept = 'application/vnd.github+json' } -TimeoutSec 10 -ErrorAction Stop
        $result = [pscustomobject]@{
            Name  = $Name
            Sha   = [string]$commit.sha
            Date  = ([datetime]$commit.commit.committer.date).ToUniversalTime()
            Error = $null
        }
        $validFor = [timespan]::FromHours(1)
    }
    catch {
        $result = [pscustomobject]@{
            Name  = $Name
            Sha   = $null
            Date  = $null
            Error = "The PSU host could not ask GitHub ($uri): $($_.Exception.Message)"
        }
        $validFor = [timespan]::FromMinutes(10)
    }
    $script:SqlWizardToolLatestCommit[$Name] = @{ Result = $result; ValidUntil = [datetime]::UtcNow + $validFor }
    $result
}
