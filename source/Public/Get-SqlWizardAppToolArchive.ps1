function Get-SqlWizardAppToolArchive {
    <#
    .SYNOPSIS
        Lists the archives of the optional tools, for the Software page and wizard step 8.

    .DESCRIPTION
        Called from the app by a signed-in user; the user comes from the
        app's $User and $Roles. Returns one entry per optional tool with its
        archive state: whether the archive is there, its size, date, and
        SHA-256. Packages carry the archives of the tools their definition
        chooses, so a chosen tool without an archive blocks Generate. The
        list holds no customer data, so every app user may read it.

        With -CheckGitHub each entry also tells whether GitHub has a newer
        version: GitHubStatus is Current when the archive holds the newest
        commit of the tool's branch, Newer when the branch has moved on,
        Unknown when the archive does not name its commit (an upload packed
        another way), Missing when there is no archive, and NotChecked when
        the PSU host got no answer from GitHub (GitHubError says why).
        LatestCommit and LatestDate describe the branch head, and CompareUrl
        shows on GitHub what changed since the stored archive. After the
        first failed request the other tools are not asked, so a PSU host
        without internet waits for one timeout only.

        With -CustomerId the entries are the archives that customer's
        packages carry: Source is Own where the customer keeps its own archive
        of the tool (plan P57), else MSP. A customer the caller has no role
        for is refused like an unknown one.

    .PARAMETER Name
        Name of one tool, for example WhoIsActive. Without it, every tool is
        returned.

    .PARAMETER CheckGitHub
        Compares each archive with the newest commit of the tool's branch on
        GitHub, asked from the PSU host.

    .PARAMETER CustomerId
        Returns the archives of this customer's packages: its own archive of a
        tool where it keeps one, else the MSP's.

    .EXAMPLE
        Get-SqlWizardAppToolArchive

        Lists the three tools with their archive state.

    .EXAMPLE
        Get-SqlWizardAppToolArchive -CheckGitHub | Where-Object -Property GitHubStatus -EQ 'Newer'

        Lists the tools whose archive GitHub has a newer version of.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [ValidateSet('MaintenanceSolution', 'WhoIsActive', 'FirstResponderKit')]
        [string]
        $Name,

        [Parameter()]
        [switch]
        $CheckGitHub,

        [Parameter()]
        [string]
        $CustomerId
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if ($CustomerId) {
        # The archives the customer's packages carry: its own where it keeps one, else the MSP's (plan P57).
        $software = Get-SqlWizardCustomerSoftware -Context $context -CustomerId $CustomerId
        if (-not $software) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Customer $CustomerId was not found.")
        }
        $archives = @($software.Archives | Where-Object -FilterScript { -not $Name -or $_.Name -eq $Name })
    }
    else {
        $archiveParameters = @{}
        if ($Name) {
            $archiveParameters['Name'] = $Name
        }
        $archives = @(Get-SqlWizardToolArchive @archiveParameters)
    }
    if ($CheckGitHub) {
        $archives = @($archives | Add-SqlWizardToolGitHubStatus)
    }
    foreach ($archive in $archives) {
        $archive
    }
}
