function Compare-SqlWizardPrerequisiteRequest {
    <#
    .SYNOPSIS
        Compares the owner team requests of a draft with the stored requests of its definition.

    .DESCRIPTION
        Phase 2 WP15, wizard step 10 (mockup 7-3). One row per request of
        the draft and per stored open request the draft no longer has, with
        Change: Unchanged (the next package carries the stored request with
        its status), New (the next package creates it), Replaced (a stored
        open request of the same team and step that the next package
        cancels for this one; Previous holds it), Dropped (the next package
        cancels it), or Verify (the run checks it; no request). Status,
        StatusBy, StatusAt, and Version describe the stored request, taken
        from its newest event that set a status. Done requests the draft no
        longer has are left out: the next package leaves them as they are.

    .PARAMETER Request
        Requests of the draft from Get-SqlWizardOwnerTeamRequest.

    .PARAMETER Stored
        Stored requests of the definition from Get-SqlWizardPrerequisiteRequest.

    .EXAMPLE
        Compare-SqlWizardPrerequisiteRequest -Request $review.Requests -Stored $stored

        Returns the gMSA request as Unchanged with status Attested, and the SPN request as Replaced.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Request,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Stored
    )

    $live = @($Stored | Where-Object -FilterScript { $_ -and $_.Status -cne 'Cancelled' })
    $keys = @{}
    foreach ($storedRequest in $live) {
        $keys[[string]$storedRequest.Id] = (Get-SqlWizardRequestKey -Request ([pscustomobject]@{ Team = $storedRequest.TeamName; Step = $storedRequest.StepName; Title = $storedRequest.Title; Details = $storedRequest.Details })).Key
    }
    $used = [System.Collections.Generic.HashSet[string]]::new()
    $newRow = {
        param ([object]$Item, [string]$Change, [object]$Match, [object]$Previous)
        $statusEvent = if ($Match) { @($Match.Events | Where-Object -FilterScript { $_.Status }) | Select-Object -Last 1 }
        [pscustomobject]@{
            PSTypeName = 'SqlWizard.RequestComparison'
            Team       = [string]$Item.Team
            Step       = [string]$Item.Step
            Mode       = [string]$Item.Mode
            Origin     = [string]$Item.Origin
            Title      = [string]$Item.Title
            Details    = [string[]]@($Item.Details)
            Change     = $Change
            RequestId  = if ($Match) { [string]$Match.Id } else { '' }
            Status     = if ($Match) { [string]$Match.Status } else { '' }
            StatusBy   = if ($statusEvent) { [string]$statusEvent.Source } else { '' }
            StatusAt   = if ($statusEvent) { $statusEvent.At } else { $null }
            Version    = if ($Match) { [int]$Match.Version } else { 0 }
            Previous   = $Previous
        }
    }

    $pending = [System.Collections.Generic.List[object]]::new()
    $rows = [System.Collections.Generic.List[object]]::new()
    foreach ($item in @($Request | Where-Object -FilterScript { $_ })) {
        if ($item.Mode -cne 'Handoff') {
            $rows.Add((& $newRow $item 'Verify' $null $null))
            continue
        }
        $key = (Get-SqlWizardRequestKey -Request $item).Key
        $match = $live | Where-Object -FilterScript { $keys[[string]$_.Id] -ceq $key -and -not $used.Contains([string]$_.Id) } | Select-Object -First 1
        if ($match) {
            $null = $used.Add([string]$match.Id)
            $rows.Add((& $newRow $item 'Unchanged' $match $null))
            continue
        }
        $row = & $newRow $item 'New' $null $null
        $rows.Add($row)
        $pending.Add($row)
    }
    # A new request of a team and step whose open request the draft drops replaces it.
    foreach ($row in $pending) {
        $previous = $live | Where-Object -FilterScript { $_.Open -and -not $used.Contains([string]$_.Id) -and $_.TeamName -eq $row.Team -and $_.StepName -ceq $row.Step } | Select-Object -First 1
        if ($previous) {
            $null = $used.Add([string]$previous.Id)
            $statusEvent = @($previous.Events | Where-Object -FilterScript { $_.Status }) | Select-Object -Last 1
            $row.Change = 'Replaced'
            $row.RequestId = [string]$previous.Id
            $row.Status = [string]$previous.Status
            $row.StatusBy = if ($statusEvent) { [string]$statusEvent.Source } else { '' }
            $row.StatusAt = if ($statusEvent) { $statusEvent.At } else { $null }
            $row.Version = [int]$previous.Version
            $row.Previous = $previous
        }
    }
    foreach ($dropped in @($live | Where-Object -FilterScript { $_.Open -and -not $used.Contains([string]$_.Id) })) {
        $rows.Add((& $newRow ([pscustomobject]@{ Team = $dropped.TeamName; Step = $dropped.StepName; Mode = 'Handoff'; Origin = ''; Title = $dropped.Title; Details = $dropped.Details }) 'Dropped' $dropped $null))
    }
    $rows.ToArray()
}
