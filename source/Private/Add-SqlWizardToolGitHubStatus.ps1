function Add-SqlWizardToolGitHubStatus {
    <#
    .SYNOPSIS
        Adds to tool archives how they compare with the newest version on GitHub.

    .DESCRIPTION
        Asks GitHub (cached for an hour by Get-SqlWizardToolLatestCommit) for
        the newest commit of each tool and adds GitHubStatus to each archive:
        Current, Newer (with a compare link), Unknown for an archive that does
        not name its commit, Missing without an archive, or NotChecked when
        GitHub cannot be asked; after the first failure the others are not
        asked again. Works for the MSP's archives and for a customer's.

    .PARAMETER Archive
        Tool archives from Get-SqlWizardToolArchive or the Archives of
        Get-SqlWizardCustomerSoftware; each gets the GitHub properties.

    .EXAMPLE
        Get-SqlWizardToolArchive | Add-SqlWizardToolGitHubStatus

        Returns the MSP's archives with their GitHub status.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory, ValueFromPipeline)]
        [System.Object[]]
        $Archive
    )

    begin {
        $failure = $null
    }
    process {
        foreach ($item in $Archive) {
            $latest = if ($failure) { $failure } else { Get-SqlWizardToolLatestCommit -Name $item.Name }
            if ($latest.Error) {
                $failure = $latest
            }
            $status = if ($latest.Error) {
                'NotChecked'
            }
            elseif (-not $item.Present) {
                'Missing'
            }
            elseif (-not $item.Commit) {
                'Unknown'
            }
            elseif ($item.Commit -eq $latest.Sha) {
                'Current'
            }
            else {
                'Newer'
            }
            $item | Add-Member -Force -NotePropertyMembers ([ordered]@{
                    GitHubStatus = $status
                    LatestCommit = $latest.Sha
                    LatestDate   = $latest.Date
                    GitHubError  = $latest.Error
                    CompareUrl   = if ($status -eq 'Newer') { "https://github.com/$($item.Repository)/compare/$($item.Commit)...$($latest.Sha)" } else { $null }
                })
            $item
        }
    }
}
