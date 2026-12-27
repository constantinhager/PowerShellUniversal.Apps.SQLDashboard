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
    $checks = [ordered]@{
        File      = [pscustomobject]@{ Name = 'File'; Label = 'A result file of Install-SqlServer.ps1 -CheckOnly'; Passed = $null; Detail = '' }
        Package   = [pscustomobject]@{ Name = 'Package'; Label = 'Content hash of a generated package of this customer'; Passed = $null; Detail = '' }
        Signature = [pscustomobject]@{ Name = 'Signature'; Label = 'Signed with a key of the profile that sets the channel'; Passed = $null; Detail = '' }
        Key       = [pscustomobject]@{ Name = 'Key'; Label = 'Key not expired or revoked'; Passed = $null; Detail = '' }
        Nonce     = [pscustomobject]@{ Name = 'Nonce'; Label = 'Nonce not seen before'; Passed = $null; Detail = '' }
        Fresh     = [pscustomobject]@{ Name = 'Fresh'; Label = 'Collected within the last 24 hours'; Passed = $null; Detail = '' }
        Requests  = [pscustomobject]@{ Name = 'Requests'; Label = 'Names requests of this definition'; Passed = $null; Detail = '' }
    }
    $set = {
        param ([string]$Name, [bool]$Passed, [string]$Detail)
        $checks[$Name].Passed = $Passed
        $checks[$Name].Detail = $Detail
    }
    $result = [pscustomobject]@{
        PSTypeName     = 'SqlWizard.CheckResultImport'
        Accepted       = $false
        FileName       = $FileName
        Checks         = @()
        DefinitionName = ''
        Version        = 0
        ContentHash    = ''
        KeyId          = ''
        ProfileName    = ''
        Collector      = ''
        CollectedAt    = $null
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

    # The file: a body and the signature over its exact text.
    $bodyText = $null
    $signature = ''
    $body = $null
    $collectedText = ''
    if ($Content.Length -gt 1MB) {
        & $set 'File' $false 'The file is larger than 1 MB.'
        return (& $finish)
    }
    try {
        $document = [System.Text.Json.JsonDocument]::Parse($Content)
        try {
            $root = $document.RootElement
            $formatElement = [System.Text.Json.JsonElement]::new()
            $bodyElement = [System.Text.Json.JsonElement]::new()
            $signatureElement = [System.Text.Json.JsonElement]::new()
            if ($root.ValueKind -ne 'Object' -or -not $root.TryGetProperty('format', [ref]$formatElement) -or $formatElement.ValueKind -ne 'String' -or $formatElement.GetString() -cne 'SqlWizardCheckResult/1' -or -not $root.TryGetProperty('body', [ref]$bodyElement) -or $bodyElement.ValueKind -ne 'Object') {
                throw 'It is not a result file of -CheckOnly from this version of the wizard: run -CheckOnly with a package generated now.'
            }
            if ($root.TryGetProperty('signature', [ref]$signatureElement) -and $signatureElement.ValueKind -eq 'String') {
                $signature = [string]$signatureElement.GetString()
            }
            $bodyText = $bodyElement.GetRawText()
            $collectedElement = [System.Text.Json.JsonElement]::new()
            if ($bodyElement.TryGetProperty('collectedAt', [ref]$collectedElement) -and $collectedElement.ValueKind -eq 'String') {
                $collectedText = [string]$collectedElement.GetString()
            }
        }
        finally {
            $document.Dispose()
        }
        $body = ConvertFrom-Json -InputObject $bodyText -AsHashtable -Depth 16
        foreach ($field in 'definitionName', 'version', 'contentHash', 'collectedAt', 'collector', 'nonce', 'requests') {
            if (-not $body.ContainsKey($field)) {
                throw "The body has no field $field."
            }
        }
    }
    catch {
        $message = if ($_.Exception -is [System.Text.Json.JsonException]) { 'The file is not JSON.' } else { $_.Exception.Message }
        & $set 'File' $false $message
        return (& $finish)
    }
    & $set 'File' $true "Collected by $($body['collector'])"
    $result.DefinitionName = [string]$body['definitionName']
    $result.Version = [int]$body['version']
    $result.ContentHash = [string]$body['contentHash']
    $result.Collector = [string]$body['collector']
    $parsedAt = [datetime]::MinValue
    $styles = [System.Globalization.DateTimeStyles]::AdjustToUniversal -bor [System.Globalization.DateTimeStyles]::AssumeUniversal
    $collectedAt = if ([datetime]::TryParseExact($collectedText, 'yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture, $styles, [ref]$parsedAt)) { $parsedAt } else { $null }
    $result.CollectedAt = $collectedAt

    # The package, and P53: anyone who sees a request of its definition may upload.
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $package = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Hash = $result.ContentHash } -CommandText 'SELECT p.Id, p.DefinitionVersionId, v.DefinitionId, v.Version, d.Name AS DefinitionName FROM Package p JOIN DefinitionVersion v ON v.Id = p.DefinitionVersionId JOIN InstallDefinition d ON d.Id = v.DefinitionId WHERE p.ContentHash = $Hash ORDER BY p.CreatedAt DESC;')
    }
    finally {
        $connection.Dispose()
    }
    $package = @($package | Where-Object -FilterScript { @(Get-SqlWizardPrerequisiteRequest -Context $Context -DefinitionId $_.DefinitionId -Status All).Count -gt 0 } | Select-Object -First 1)
    if ($package.Count -eq 0) {
        & $set 'Package' $false "No generated package of a customer whose requests you see has the content hash $(if ($result.ContentHash.Length -ge 12) { $result.ContentHash.Substring(0, 12) } else { $result.ContentHash })."
        return (& $finish)
    }
    $package = $package[0]
    if ([string]$package.DefinitionName -cne $result.DefinitionName -or [int]$package.Version -ne $result.Version) {
        & $set 'Package' $false "The content hash belongs to $($package.DefinitionName) version $($package.Version), but the file names $($result.DefinitionName) version $($result.Version)."
        return (& $finish)
    }
    & $set 'Package' $true "$($package.DefinitionName) version $($package.Version)"

    # The signature: a key of the profile that sets the channel for this version (Manual, or Direct for custom steps).
    $verification = Get-SqlWizardVerificationProfile -Context $Context -DefinitionVersionId $package.DefinitionVersionId
    $result.ProfileName = $verification.ProfileName
    $matchedKey = $null
    if (-not $verification.ProfileId) {
        & $set 'Signature' $false "No profile of version $($package.Version) sets a verification channel, so no key signs its results. Set Manual upload or Direct on the card Verification of a profile and create a key."
    }
    elseif ($signature -notmatch '^HMACSHA256:([0-9a-fA-F]{64})$') {
        & $set 'Signature' $false 'The file is unsigned: the run host has no key in the secret SqlWizardResultKey. Store the key PSU showed and run -CheckOnly again.'
    }
    else {
        $signatureBytes = [System.Convert]::FromHexString($Matches[1])
        $bodyBytes = [System.Text.Encoding]::UTF8.GetBytes($bodyText)
        $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
        try {
            $keys = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ ProfileId = $verification.ProfileId } -CommandText 'SELECT KeyId, SecretName, ExpiresAt, AcceptedUntil, RevokedAt, RevokedBy FROM SigningKey WHERE ProfileId = $ProfileId ORDER BY CreatedAt DESC;')
        }
        finally {
            $connection.Dispose()
        }
        $namedKey = [string]$body['keyId']
        $candidates = if ($namedKey) { @($keys | Where-Object -FilterScript { $_.KeyId -ceq $namedKey }) } else { $keys }
        if ($namedKey -and $candidates.Count -eq 0) {
            & $set 'Signature' $false "The file names the key $namedKey, which is not a key of $($verification.ProfileName)."
        }
        else {
            foreach ($candidate in $candidates) {
                try {
                    $secret = Get-SqlWizardSigningSecret -Name $candidate.SecretName
                }
                catch {
                    # A revoked key has no secret any more; it cannot match.
                    continue
                }
                $hmac = [System.Security.Cryptography.HMACSHA256]::new([System.Convert]::FromBase64String($secret))
                try {
                    $expected = $hmac.ComputeHash($bodyBytes)
                }
                finally {
                    $hmac.Dispose()
                }
                if ([System.Security.Cryptography.CryptographicOperations]::FixedTimeEquals($expected, $signatureBytes)) {
                    $matchedKey = $candidate
                    break
                }
            }
            if ($matchedKey) {
                $result.KeyId = $matchedKey.KeyId
                & $set 'Signature' $true "Key $($matchedKey.KeyId) of $($verification.ProfileName)"
            }
            else {
                & $set 'Signature' $false "The signature matches no key of $($verification.ProfileName) that PSU holds: the file was changed, or it was signed with another key."
            }
        }
    }
    if ($matchedKey) {
        $acceptedUntil = [datetime]::Parse($matchedKey.AcceptedUntil, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()
        if ($matchedKey.RevokedAt) {
            & $set 'Key' $false "The key $($matchedKey.KeyId) was revoked by $($matchedKey.RevokedBy)."
        }
        elseif ($Now -ge $acceptedUntil) {
            & $set 'Key' $false "The key $($matchedKey.KeyId) is no longer accepted since $($acceptedUntil.ToString('yyyy-MM-dd HH:mm')) UTC: store the current key on the run host and run -CheckOnly again."
        }
        else {
            & $set 'Key' $true "Accepted until $($acceptedUntil.ToString('yyyy-MM-dd')) UTC"
        }
    }

    # The nonce and the age.
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $seen = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Nonce = [string]$body['nonce'] } -CommandText 'SELECT UploadedAt, UploadedBy FROM CheckResult WHERE Nonce = $Nonce;')
        $requestRows = @(foreach ($entry in @($body['requests'] | Where-Object -FilterScript { $_ -is [System.Collections.IDictionary] })) {
                $row = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ DefinitionId = $package.DefinitionId; Key = [string]$entry['requestKey'] } -CommandText "SELECT Id, Title, TeamName, StepName, Status, LastCheckedAt FROM PrerequisiteRequest WHERE DefinitionId = `$DefinitionId AND RequestKey = `$Key ORDER BY CASE WHEN Status = 'Cancelled' THEN 1 ELSE 0 END, UpdatedAt DESC LIMIT 1;")
                [pscustomobject]@{ Entry = $entry; Row = if ($row.Count -gt 0) { $row[0] } else { $null } }
            })
    }
    finally {
        $connection.Dispose()
    }
    if (-not [string]$body['nonce']) {
        & $set 'Nonce' $false 'The file has no nonce.'
    }
    elseif ($seen.Count -gt 0) {
        & $set 'Nonce' $false "This file was uploaded before, by $($seen[0].UploadedBy) on $(([datetime]::Parse($seen[0].UploadedAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind)).ToUniversalTime().ToString('yyyy-MM-dd HH:mm')) UTC."
    }
    else {
        & $set 'Nonce' $true ''
    }
    if (-not $collectedAt) {
        & $set 'Fresh' $false 'The file has no valid collection time.'
    }
    elseif ($collectedAt -gt $Now.AddMinutes(10)) {
        & $set 'Fresh' $false "Collected $($collectedAt.ToString('yyyy-MM-dd HH:mm')) UTC, in the future: check the clock of the run host."
    }
    elseif (($Now - $collectedAt).TotalHours -gt 24) {
        & $set 'Fresh' $false "Collected $($collectedAt.ToString('yyyy-MM-dd HH:mm')) UTC, $([int][Math]::Floor(($Now - $collectedAt).TotalHours)) hours ago: run -CheckOnly again."
    }
    else {
        & $set 'Fresh' $true "Collected $($collectedAt.ToString('yyyy-MM-dd HH:mm')) UTC"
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
