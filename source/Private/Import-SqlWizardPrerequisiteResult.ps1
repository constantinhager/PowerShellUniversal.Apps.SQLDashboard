function Import-SqlWizardPrerequisiteResult {
    <#
    .SYNOPSIS
        Checks an uploaded result file of -CheckOnly and applies it to the owner team requests.

    .DESCRIPTION
        Phase 2 WP16 slice 2 (spec V1 to V4, plan P52 to P54). PSU accepts
        the file only when all of these hold: it is a result file of
        Install-SqlServer.ps1 -CheckOnly; its content hash is a generated
        package of a definition whose requests the uploader sees (P53); it
        is signed (HMAC-SHA256 over the exact text of its body) with a key
        of the profile that sets the channel for that version; the
        key is neither expired nor revoked; its nonce was not seen before;
        it was collected within the last 24 hours; and every request it
        names is a request of that definition. A refused file changes
        nothing, and each check says why. An accepted file is stored with
        its nonce, and each request it names gets an event in its timeline:
        Fulfilled sets Verified, also after Attested (P54, the latest check
        wins). Open sets Checking while nobody has done the work yet
        (Created, Sent, Checking) and CheckFailed after Attested, Verified,
        or CheckFailed, where the work was reported done; a cancelled
        request, a request with a later check, and an outcome Error or
        NotChecked keep their status. The signature, not the uploader, is
        the proof, so the requests of every team the file names change.

    .PARAMETER Context
        Data context from New-SqlWizardDataContext.

    .PARAMETER Content
        Text of the uploaded result file, at most 1 MB.

    .PARAMETER FileName
        Name of the uploaded file, kept with the accepted result.

    .PARAMETER Now
        Moment the checks use; defaults to the current UTC time.

    .EXAMPLE
        Import-SqlWizardPrerequisiteResult -Context $context -Content $text -FileName 'prerequisites-20261226-104012.json'

        Returns Accepted, the checks, and the status change of each request.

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

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $Content,

        [Parameter()]
        [ValidateLength(1, 260)]
        [string]
        $FileName = 'result.json',

        [Parameter()]
        [datetime]
        $Now = [datetime]::UtcNow
    )

    $Now = $Now.ToUniversalTime()
    $test = Test-SqlWizardResultFile -Context $Context -Content $Content -Format 'SqlWizardCheckResult/1' -Now $Now
    $checks = $test.Checks
    $checks['Requests'] = [pscustomobject]@{ Name = 'Requests'; Label = 'Names requests of this definition'; Passed = $null; Detail = '' }
    $set = {
        param ([string]$Name, [bool]$Passed, [string]$Detail)
        $checks[$Name].Passed = $Passed
        $checks[$Name].Detail = $Detail
    }
    $result = [pscustomobject]@{
        PSTypeName     = 'SqlWizard.CheckResultImport'
        Kind           = 'CheckResult'
        Accepted       = $false
        FileName       = $FileName
        Checks         = @()
        DefinitionName = $test.DefinitionName
        Version        = $test.Version
        ContentHash    = $test.ContentHash
        KeyId          = $test.KeyId
        ProfileName    = $test.ProfileName
        Collector      = $test.Collector
        CollectedAt    = $test.CollectedAt
        Changes        = @()
    }
    $finish = {
        $result.Checks = @($checks.Values)
        if (-not $result.Accepted) {
            $failed = @($checks.Values | Where-Object -FilterScript { $_.Passed -eq $false } | ForEach-Object -Process { "$($_.Name): $($_.Detail)" })
            Write-PSFMessage -Level Warning -Message "Refused the check result '$FileName' uploaded by $($Context.UserName): $($failed -join '; ')" -Tag 'CheckResult', 'Denied' -Data @{ FileName = $FileName; UserName = $Context.UserName; ContentHash = $result.ContentHash }
        }
        $result
    }
    if ($test.Stopped) {
        return (& $finish)
    }
    $body = $test.Body
    $bodyText = $test.BodyText
    $package = $test.Package
    $matchedKey = $test.Key
    $collectedAt = $test.CollectedAt

    # Every request the file names must be a request of the definition.
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $requestRows = @(foreach ($entry in @($body['requests'] | Where-Object -FilterScript { $_ -is [System.Collections.IDictionary] })) {
                $row = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ DefinitionId = $package.DefinitionId; Key = [string]$entry['requestKey'] } -CommandText "SELECT Id, Title, TeamName, StepName, Status, LastCheckedAt FROM PrerequisiteRequest WHERE DefinitionId = `$DefinitionId AND RequestKey = `$Key ORDER BY CASE WHEN Status = 'Cancelled' THEN 1 ELSE 0 END, UpdatedAt DESC LIMIT 1;")
                [pscustomobject]@{ Entry = $entry; Row = if ($row.Count -gt 0) { $row[0] } else { $null } }
            })
    }
    finally {
        $connection.Dispose()
    }
    $unknown = @($requestRows | Where-Object -FilterScript { -not $_.Row })
    if ($requestRows.Count -eq 0) {
        & $set 'Requests' $false 'The file names no request: the package has no request in the mode Handoff.'
    }
    elseif ($unknown.Count -gt 0) {
        & $set 'Requests' $false "The file names $($unknown.Count) request(s) that $($package.DefinitionName) does not have: $(@($unknown | ForEach-Object -Process { [string]$_.Entry['title'] }) -join ', ')."
    }
    else {
        & $set 'Requests' $true "$($requestRows.Count) request(s)"
    }

    if (@($checks.Values | Where-Object -FilterScript { $_.Passed -ne $true }).Count -gt 0) {
        return (& $finish)
    }

    # Accepted: store the result and apply the outcomes (P54: the latest check wins).
    $nowText = $Now.ToString('o')
    $collectedText = $collectedAt.ToString('o')
    $source = "the result of $($result.Collector) (collected $($collectedAt.ToString('yyyy-MM-dd HH:mm')) UTC, key $($matchedKey.KeyId)), uploaded by $($Context.UserName)"
    $changes = [System.Collections.Generic.List[object]]::new()
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $transaction = $connection.BeginTransaction()
        try {
            $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{
                Id           = [guid]::NewGuid().ToString()
                Nonce        = [string]$body['nonce']
                DefinitionId = $package.DefinitionId
                PackageId    = $package.Id
                KeyId        = $matchedKey.KeyId
                Collector    = $result.Collector
                CollectedAt  = $collectedText
                UploadedAt   = $nowText
                UploadedBy   = $Context.UserName
                FileName     = $FileName
                Body         = $bodyText
            } -CommandText 'INSERT INTO CheckResult (Id, Nonce, DefinitionId, PackageId, KeyId, Collector, CollectedAt, UploadedAt, UploadedBy, FileName, Body) VALUES ($Id, $Nonce, $DefinitionId, $PackageId, $KeyId, $Collector, $CollectedAt, $UploadedAt, $UploadedBy, $FileName, $Body);'
            foreach ($item in $requestRows) {
                $row = $item.Row
                $outcome = [string]$item.Entry['outcome']
                $observed = @($item.Entry['observed'] | Where-Object -FilterScript { $_ -is [System.Collections.IDictionary] } | ForEach-Object -Process { "$($_['computerName']): $(if ($_['message']) { $_['message'] } else { $_['status'] })" }) -join '; '
                $lastChecked = if ($row.LastCheckedAt) { [datetime]::Parse($row.LastCheckedAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime() } else { $null }
                $target = $null
                $note = ''
                if ($row.Status -ceq 'Cancelled') {
                    $note = 'Cancelled, unchanged'
                }
                elseif ($lastChecked -and $lastChecked -gt $collectedAt) {
                    $note = 'A later check exists, unchanged'
                }
                elseif ($outcome -ceq 'Fulfilled') {
                    $target = 'Verified'
                }
                elseif ($outcome -ceq 'Open') {
                    # Not done yet is no failure: CheckFailed only where the work was reported done (owner, 2026-12-27).
                    $target = if ($row.Status -cin 'Created', 'Sent', 'Checking') { 'Checking' } else { 'CheckFailed' }
                }
                else {
                    $note = "$outcome, unchanged"
                }
                $newStatus = if ($target) { $target } else { [string]$row.Status }
                $statusChanged = $newStatus -cne [string]$row.Status
                if ($row.Status -cne 'Cancelled' -and -not $note.StartsWith('A later check')) {
                    $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{ Id = $row.Id; Status = $newStatus; Checked = $collectedText; Now = $nowText } -CommandText 'UPDATE PrerequisiteRequest SET Status = $Status, LastCheckedAt = $Checked, UpdatedAt = $Now WHERE Id = $Id;'
                }
                $verb = switch ($target) { 'Verified' { 'Verified' } 'CheckFailed' { 'Check failed' } 'Checking' { 'Not done yet, checked' } default { 'Checked' } }
                $message = "$verb by $source$(if ($note) { " ($note)" }): $(if ($observed) { $observed } else { $outcome })"
                if ($message.Length -gt 1000) {
                    $message = $message.Substring(0, 997) + '...'
                }
                $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{ EventId = [guid]::NewGuid().ToString(); Id = $row.Id; Now = $nowText; Source = $Context.UserName; Status = $(if ($statusChanged) { $newStatus } else { '' }); Message = $message } -CommandText 'INSERT INTO RequestEvent (Id, RequestId, At, Source, Status, Message) VALUES ($EventId, $Id, $Now, $Source, $Status, $Message);'
                $changes.Add([pscustomobject]@{
                        PSTypeName = 'SqlWizard.CheckResultChange'
                        RequestId  = $row.Id
                        Title      = $row.Title
                        Team       = $row.TeamName
                        Step       = $row.StepName
                        Outcome    = $outcome
                        From       = [string]$row.Status
                        To         = $newStatus
                        Changed    = $statusChanged
                        Note       = $note
                    })
            }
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
    $result.Accepted = $true
    $result.Changes = $changes.ToArray()
    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) uploaded the check result '$FileName' of $($package.DefinitionName) version $($package.Version) (key $($matchedKey.KeyId)): $(@($changes | ForEach-Object -Process { "$($_.Title) $($_.From) -> $($_.To)" }) -join '; ')" -Tag 'CheckResult', 'Audit' -Data @{ FileName = $FileName; UserName = $Context.UserName; PackageId = $package.Id; KeyId = $matchedKey.KeyId }
    & $finish
}
