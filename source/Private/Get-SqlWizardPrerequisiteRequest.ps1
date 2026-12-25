function Get-SqlWizardPrerequisiteRequest {
    <#
    .SYNOPSIS
        Returns the prerequisite requests the caller may see, with their timeline.

    .DESCRIPTION
        Phase 2 plan P22, P47, and P50. A role of the customer and the PSU
        role Administrator see every team's requests of the customer; the
        role of an owner team sees that team's requests only
        (Get-SqlWizardRequestScope). Status Open means Created, Sent,
        Checking, or CheckFailed; Done means Verified or Attested. Each
        request has its definition and version, its package, the team, the
        step, the details, the Markdown and the script, the events oldest
        first, LastChange (the newest event), and CanMarkDone, which is true
        for an open request when the caller is a member of its team, the
        customer's Admin, or an Administrator.

    .PARAMETER Context
        Data context of the caller, from New-SqlWizardDataContext.

    .PARAMETER CustomerId
        Only the requests of this customer.

    .PARAMETER DefinitionId
        Only the requests of this install definition, any version.

    .PARAMETER DefinitionVersionId
        Only the requests carried by this definition version.

    .PARAMETER Id
        Only the prerequisite request with this ID.

    .PARAMETER Status
        Open, Done, Cancelled, or All (default).

    .EXAMPLE
        Get-SqlWizardPrerequisiteRequest -Context $context -CustomerId $lab.Id -Status Open

        Returns the open requests of Lab that the caller sees.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter()]
        [string]
        $CustomerId,

        [Parameter()]
        [string]
        $DefinitionId,

        [Parameter()]
        [string]
        $DefinitionVersionId,

        [Parameter()]
        [string]
        $Id,

        [Parameter()]
        [ValidateSet('Open', 'Done', 'Cancelled', 'All')]
        [string]
        $Status = 'All'
    )

    $statuses = switch ($Status) {
        'Open' { 'Created', 'Sent', 'Checking', 'CheckFailed' }
        'Done' { 'Verified', 'Attested' }
        'Cancelled' { 'Cancelled' }
        default { 'Created', 'Sent', 'Checking', 'CheckFailed', 'Verified', 'Attested', 'Cancelled' }
    }
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $scope = Get-SqlWizardRequestScope -Context $Context -Connection $connection
        if ($scope.Count -eq 0) {
            return
        }
        $rows = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{
                CustomerId = $(if ($CustomerId) { $CustomerId } else { $null }); DefinitionId = $(if ($DefinitionId) { $DefinitionId } else { $null }); VersionId = $(if ($DefinitionVersionId) { $DefinitionVersionId } else { $null }); Id = $(if ($Id) { $Id } else { $null })
            } -CommandText @'
SELECT r.Id, d.CustomerId, c.Name AS CustomerName, r.DefinitionId, d.Name AS DefinitionName, r.DefinitionVersionId, v.Version,
       r.PackageId, p.FilePath, r.OwnerTeamId, r.TeamName, r.StepName, r.Status, r.Title, r.Objects, r.Markdown, r.Script,
       r.CreatedAt, r.UpdatedAt, r.LastCheckedAt
FROM PrerequisiteRequest r
JOIN InstallDefinition d ON d.Id = r.DefinitionId
JOIN Customer c ON c.Id = d.CustomerId
JOIN DefinitionVersion v ON v.Id = r.DefinitionVersionId
JOIN Package p ON p.Id = r.PackageId
WHERE ($CustomerId IS NULL OR d.CustomerId = $CustomerId)
  AND ($DefinitionId IS NULL OR r.DefinitionId = $DefinitionId)
  AND ($VersionId IS NULL OR r.DefinitionVersionId = $VersionId)
  AND ($Id IS NULL OR r.Id = $Id)
ORDER BY d.Name, v.Version DESC, r.TeamName, r.CreatedAt, r.Title;
'@)
        foreach ($row in $rows) {
            $customerScope = $scope[[string]$row.CustomerId]
            if (-not $customerScope -or [string]$row.Status -cnotin $statuses) {
                continue
            }
            $isMember = $row.OwnerTeamId -and [string]$row.OwnerTeamId -in $customerScope.TeamIds
            if (-not $customerScope.AllTeams -and -not $isMember) {
                continue
            }
            $events = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Id = $row.Id } -CommandText 'SELECT At, Source, Status, Message FROM RequestEvent WHERE RequestId = $Id ORDER BY At, rowid;' | ForEach-Object -Process {
                    [pscustomobject]@{
                        PSTypeName = 'SqlWizard.RequestEvent'
                        At         = [datetime]::Parse([string]$_.At, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind)
                        Source     = [string]$_.Source
                        Status     = [string]$_.Status
                        Message    = [string]$_.Message
                    }
                })
            $objects = ConvertFrom-Json -InputObject ([string]$row.Objects) -AsHashtable
            $open = [string]$row.Status -cin 'Created', 'Sent', 'Checking', 'CheckFailed'
            [pscustomobject]@{
                PSTypeName          = 'SqlWizard.PrerequisiteRequest'
                Id                  = [string]$row.Id
                CustomerId          = [string]$row.CustomerId
                CustomerName        = [string]$row.CustomerName
                DefinitionId        = [string]$row.DefinitionId
                DefinitionName      = [string]$row.DefinitionName
                DefinitionVersionId = [string]$row.DefinitionVersionId
                Version             = [int]$row.Version
                PackageId           = [string]$row.PackageId
                PackageName         = [System.IO.Path]::GetFileName([string]$row.FilePath)
                OwnerTeamId         = [string]$row.OwnerTeamId
                TeamName            = [string]$row.TeamName
                StepName            = [string]$row.StepName
                Status              = [string]$row.Status
                Open                = $open
                Title               = [string]$row.Title
                Details             = [string[]]@($objects['details'])
                Markdown            = [string]$row.Markdown
                Script              = [string]$row.Script
                CreatedAt           = [datetime]::Parse([string]$row.CreatedAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind)
                UpdatedAt           = [datetime]::Parse([string]$row.UpdatedAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind)
                Events              = $events
                LastChange          = if ($events.Count -gt 0) { $events[-1] } else { $null }
                CanMarkDone         = $open -and ($customerScope.Admin -or $isMember)
            }
        }
    }
    finally {
        $connection.Dispose()
    }
}
