function Invoke-SqlWizardDirectVerification {
    <#
    .SYNOPSIS
        Checks the open requests of the direct channel against Active Directory and applies the outcomes.

    .DESCRIPTION
        Phase 2 plan P23, WP16 slice 3. Takes the requests that are
        Created, Sent, Checking, CheckFailed, or Attested, carry check data
        (the built-in steps GmsaAccount and Spn), and belong to a version
        whose profiles set the channel Direct (Get-SqlWizardVerificationProfile).
        Each is checked with Test-SqlWizardDirectCheck: Fulfilled sets
        Verified (P54, the latest check wins). Open sets Checking while
        nobody has done the work yet (Created, Sent, Checking) and
        CheckFailed after Attested or CheckFailed, where the work was
        reported done; an Error keeps the status. A status change gets an event in the
        request's timeline; every checked request gets its LastCheckedAt.
        Each run is recorded in VerificationRun. Checks no permission: the
        PSU schedule runs it for all definitions, and the app's Re-run
        verification for one definition after it checked the caller.

    .PARAMETER Context
        Data context from New-SqlWizardDataContext; its user name is recorded.

    .PARAMETER DefinitionId
        Checks only the requests of this install definition; all when omitted.

    .PARAMETER Trigger
        Schedule for the PSU schedule, User for Re-run verification.

    .EXAMPLE
        Invoke-SqlWizardDirectVerification -Context $context -DefinitionId $definition.Id -Trigger User

        Checks the direct requests of the definition now and returns what changed.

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
        $DefinitionId,

        [Parameter()]
        [ValidateSet('Schedule', 'User')]
        [string]
        $Trigger = 'User'
    )

    $startedAt = [datetime]::UtcNow
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $rows = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ DefinitionId = $(if ($DefinitionId) { $DefinitionId } else { $null }) } -CommandText @'
SELECT Id, DefinitionId, DefinitionVersionId, Title, TeamName, StepName, Status, CheckData
FROM PrerequisiteRequest
WHERE Status IN ('Created', 'Sent', 'Checking', 'CheckFailed', 'Attested') AND CheckData IS NOT NULL
  AND ($DefinitionId IS NULL OR DefinitionId = $DefinitionId)
ORDER BY DefinitionId, TeamName, CreatedAt;
'@)
    }
    finally {
        $connection.Dispose()
    }

    $channels = @{}
    $direct = @(foreach ($row in $rows) {
            if (-not $channels.ContainsKey([string]$row.DefinitionVersionId)) {
                $channels[[string]$row.DefinitionVersionId] = (Get-SqlWizardVerificationProfile -Context $Context -DefinitionVersionId $row.DefinitionVersionId).Channel
            }
            if ($channels[[string]$row.DefinitionVersionId] -ceq 'Direct') {
                $row
            }
        })

    $source = if ($Trigger -eq 'Schedule') { 'the PSU schedule' } else { $Context.UserName }
    $results = [System.Collections.Generic.List[object]]::new()
    foreach ($row in $direct) {
        $check = Test-SqlWizardDirectCheck -Check (ConvertFrom-Json -InputObject $row.CheckData -AsHashtable)
        # Not done yet is no failure: CheckFailed only where the work was reported done (owner, 2026-12-27).
        $target = switch ($check.Outcome) {
            'Fulfilled' { 'Verified' }
            'Open' { if ($row.Status -cin 'Created', 'Sent', 'Checking') { 'Checking' } else { 'CheckFailed' } }
            default { $null }
        }
        $results.Add([pscustomobject]@{
                PSTypeName = 'SqlWizard.DirectVerificationResult'
                RequestId  = [string]$row.Id
                Title      = [string]$row.Title
                Team       = [string]$row.TeamName
                Step       = [string]$row.StepName
                Outcome    = $check.Outcome
                Message    = $check.Message
                From       = [string]$row.Status
                To         = if ($target) { $target } else { [string]$row.Status }
                Changed    = [bool]($target -and $target -cne $row.Status)
            })
    }

    $finishedAt = [datetime]::UtcNow
    $errors = @($results | Where-Object -Property Outcome -EQ 'Error' | ForEach-Object -Process { $_.Message } | Sort-Object -Unique)
    $errorText = $errors -join ' '
    if ($errorText.Length -gt 1000) {
        $errorText = $errorText.Substring(0, 997) + '...'
    }
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $transaction = $connection.BeginTransaction()
        try {
            foreach ($item in $results) {
                $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{ Id = $item.RequestId; Status = $item.To; Now = $finishedAt.ToString('o') } -CommandText 'UPDATE PrerequisiteRequest SET Status = $Status, LastCheckedAt = $Now, UpdatedAt = CASE WHEN Status = $Status THEN UpdatedAt ELSE $Now END WHERE Id = $Id;'
                if ($item.Changed) {
                    $verb = switch ($item.To) { 'Verified' { 'Verified' } 'Checking' { 'Not done yet, checked' } default { 'Check failed' } }
                    $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{ EventId = [guid]::NewGuid().ToString(); Id = $item.RequestId; Now = $finishedAt.ToString('o'); Source = 'Direct check'; Status = $item.To; Message = "$verb by the direct check of $source`: $($item.Message)" } -CommandText 'INSERT INTO RequestEvent (Id, RequestId, At, Source, Status, Message) VALUES ($EventId, $Id, $Now, $Source, $Status, $Message);'
                }
            }
            $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{
                Id           = [guid]::NewGuid().ToString()
                DefinitionId = $(if ($DefinitionId) { $DefinitionId } else { $null })
                Trigger      = $Trigger
                UserName     = $Context.UserName
                StartedAt    = $startedAt.ToString('o')
                FinishedAt   = $finishedAt.ToString('o')
                Checked      = $results.Count
                Changed      = @($results | Where-Object -Property Changed).Count
                Error        = $errorText
            } -CommandText 'INSERT INTO VerificationRun (Id, DefinitionId, Trigger, UserName, StartedAt, FinishedAt, Checked, Changed, Error) VALUES ($Id, $DefinitionId, $Trigger, $UserName, $StartedAt, $FinishedAt, $Checked, $Changed, $Error);'
            $transaction.Commit()
        }
        catch {
            $transaction.Rollback()
            throw
        }
        finally {
            $transaction.Dispose()
        }
    }
    finally {
        $connection.Dispose()
    }

    $changedCount = @($results | Where-Object -Property Changed).Count
    $level = if ($errors.Count -gt 0) { 'Warning' } else { 'Verbose' }
    Write-PSFMessage -Level $level -Message "Direct check by ${source}: $($results.Count) request(s) checked, $changedCount changed$(if ($errors.Count -gt 0) { "; $errorText" })." -Tag 'Verification', 'Audit' -Data @{ DefinitionId = $DefinitionId; Trigger = $Trigger; UserName = $Context.UserName }
    [pscustomobject]@{
        PSTypeName = 'SqlWizard.DirectVerification'
        Checked    = $results.Count
        Changed    = $changedCount
        Errors     = [string[]]$errors
        Results    = $results.ToArray()
        FinishedAt = $finishedAt
    }
}
