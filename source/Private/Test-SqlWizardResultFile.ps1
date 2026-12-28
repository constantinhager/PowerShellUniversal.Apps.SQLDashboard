function Test-SqlWizardResultFile {
    <#
    .SYNOPSIS
        Runs the checks every uploaded file of a run host must pass (spec V3).

    .DESCRIPTION
        Phase 2 WP16 and WP17 (spec V1 to V4, plan P52, P53, P55). Shared by
        the check result of -CheckOnly and the inventory of every run, so both
        follow one validation path. The file must have the given format and
        the body fields; its content hash must be a generated package that
        the uploader may upload for: a check result by anyone who sees a
        request of the definition (P53), an inventory also by the customer's
        Author. It must be signed (HMAC-SHA256 over the exact text of its
        body) with a key of the profile that sets the verification channel of
        that version, the key neither expired nor revoked, the nonce not seen
        before in either kind of file, and the file collected within the last
        24 hours. Returns the checks in order with their outcome and detail,
        the parsed body, the package, and the matched key; Stopped is set
        when the file or the package failed, so the later checks did not run.

    .PARAMETER Context
        Data context from New-SqlWizardDataContext.

    .PARAMETER Content
        Text of the uploaded file, at most 1 MB.

    .PARAMETER Format
        Format the file must have: SqlWizardCheckResult/1 or SqlWizardInventory/1.

    .PARAMETER Now
        Moment the checks use; defaults to the current UTC time.

    .EXAMPLE
        $test = Test-SqlWizardResultFile -Context $context -Content $text -Format 'SqlWizardInventory/1'

        Returns Checks, Body, Package, Key, and Stopped.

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

        [Parameter(Mandatory)]
        [ValidateSet('SqlWizardCheckResult/1', 'SqlWizardInventory/1')]
        [string]
        $Format,

        [Parameter()]
        [datetime]
        $Now = [datetime]::UtcNow
    )

    $Now = $Now.ToUniversalTime()
    $inventory = $Format -ceq 'SqlWizardInventory/1'
    $checks = [ordered]@{
        File      = [pscustomobject]@{ Name = 'File'; Label = $(if ($inventory) { 'An inventory file of Install-SqlServer.ps1' } else { 'A result file of Install-SqlServer.ps1 -CheckOnly' }); Passed = $null; Detail = '' }
        Package   = [pscustomobject]@{ Name = 'Package'; Label = 'Content hash of a generated package of this customer'; Passed = $null; Detail = '' }
        Signature = [pscustomobject]@{ Name = 'Signature'; Label = 'Signed with a key of the profile that sets the channel'; Passed = $null; Detail = '' }
        Key       = [pscustomobject]@{ Name = 'Key'; Label = 'Key not expired or revoked'; Passed = $null; Detail = '' }
        Nonce     = [pscustomobject]@{ Name = 'Nonce'; Label = 'Nonce not seen before'; Passed = $null; Detail = '' }
        Fresh     = [pscustomobject]@{ Name = 'Fresh'; Label = 'Collected within the last 24 hours'; Passed = $null; Detail = '' }
    }
    $set = {
        param ([string]$Name, [bool]$Passed, [string]$Detail)
        $checks[$Name].Passed = $Passed
        $checks[$Name].Detail = $Detail
    }
    $test = [pscustomobject]@{
        PSTypeName     = 'SqlWizard.ResultFileTest'
        Checks         = $checks
        Stopped        = $true
        Body           = $null
        BodyText       = ''
        Package        = $null
        Key            = $null
        DefinitionName = ''
        Version        = 0
        ContentHash    = ''
        KeyId          = ''
        ProfileName    = ''
        Collector      = ''
        CollectedAt    = $null
    }
    $listField = if ($inventory) { 'nodes' } else { 'requests' }

    # The file: a body and the signature over its exact text.
    $signature = ''
    $collectedText = ''
    if ($Content.Length -gt 1MB) {
        & $set 'File' $false 'The file is larger than 1 MB.'
        return $test
    }
    try {
        $document = [System.Text.Json.JsonDocument]::Parse($Content)
        try {
            $root = $document.RootElement
            $formatElement = [System.Text.Json.JsonElement]::new()
            $bodyElement = [System.Text.Json.JsonElement]::new()
            $signatureElement = [System.Text.Json.JsonElement]::new()
            if ($root.ValueKind -ne 'Object' -or -not $root.TryGetProperty('format', [ref]$formatElement) -or $formatElement.ValueKind -ne 'String' -or $formatElement.GetString() -cne $Format -or -not $root.TryGetProperty('body', [ref]$bodyElement) -or $bodyElement.ValueKind -ne 'Object') {
                throw $(if ($inventory) { 'It is not an inventory file from this version of the wizard: run a package generated now.' } else { 'It is not a result file of -CheckOnly from this version of the wizard: run -CheckOnly with a package generated now.' })
            }
            if ($root.TryGetProperty('signature', [ref]$signatureElement) -and $signatureElement.ValueKind -eq 'String') {
                $signature = [string]$signatureElement.GetString()
            }
            $test.BodyText = $bodyElement.GetRawText()
            $collectedElement = [System.Text.Json.JsonElement]::new()
            if ($bodyElement.TryGetProperty('collectedAt', [ref]$collectedElement) -and $collectedElement.ValueKind -eq 'String') {
                $collectedText = [string]$collectedElement.GetString()
            }
        }
        finally {
            $document.Dispose()
        }
        $body = ConvertFrom-Json -InputObject $test.BodyText -AsHashtable -Depth 16
        foreach ($field in 'definitionName', 'version', 'contentHash', 'collectedAt', 'collector', 'nonce', $listField) {
            if (-not $body.ContainsKey($field)) {
                throw "The body has no field $field."
            }
        }
    }
    catch {
        $message = if ($_.Exception -is [System.Text.Json.JsonException] -or $_.Exception.InnerException -is [System.Text.Json.JsonException]) { 'The file is not JSON.' } else { $_.Exception.Message }
        & $set 'File' $false $message
        return $test
    }
    $test.Body = $body
    & $set 'File' $true "Collected by $($body['collector'])"
    $test.DefinitionName = [string]$body['definitionName']
    $test.Version = [int]$body['version']
    $test.ContentHash = [string]$body['contentHash']
    $test.Collector = [string]$body['collector']
    $parsedAt = [datetime]::MinValue
    $styles = [System.Globalization.DateTimeStyles]::AdjustToUniversal -bor [System.Globalization.DateTimeStyles]::AssumeUniversal
    $collectedAt = if ([datetime]::TryParseExact($collectedText, 'yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture, $styles, [ref]$parsedAt)) { $parsedAt } else { $null }
    $test.CollectedAt = $collectedAt

    # The package, and who may upload for it: P53, and for an inventory also the customer's Author.
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $packages = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Hash = $test.ContentHash } -CommandText 'SELECT p.Id, p.DefinitionVersionId, v.DefinitionId, v.Version, d.Name AS DefinitionName, d.CustomerId FROM Package p JOIN DefinitionVersion v ON v.Id = p.DefinitionVersionId JOIN InstallDefinition d ON d.Id = v.DefinitionId WHERE p.ContentHash = $Hash ORDER BY p.CreatedAt DESC;')
        $access = if ($inventory) { Get-SqlWizardCustomerAccess -Context $Context -Connection $connection } else { @{} }
    }
    finally {
        $connection.Dispose()
    }
    $package = @($packages | Where-Object -FilterScript {
            ($inventory -and $access[[string]$_.CustomerId] -eq 'Author') -or
            @(Get-SqlWizardPrerequisiteRequest -Context $Context -DefinitionId $_.DefinitionId -Status All).Count -gt 0
        } | Select-Object -First 1)
    if ($package.Count -eq 0) {
        $hashText = if ($test.ContentHash.Length -ge 12) { $test.ContentHash.Substring(0, 12) } else { $test.ContentHash }
        & $set 'Package' $false $(if ($inventory) { "No generated package of a customer you author or whose requests you see has the content hash $hashText." } else { "No generated package of a customer whose requests you see has the content hash $hashText." })
        return $test
    }
    $package = $package[0]
    if ([string]$package.DefinitionName -cne $test.DefinitionName -or [int]$package.Version -ne $test.Version) {
        & $set 'Package' $false "The content hash belongs to $($package.DefinitionName) version $($package.Version), but the file names $($test.DefinitionName) version $($test.Version)."
        return $test
    }
    $test.Package = $package
    $test.Stopped = $false
    & $set 'Package' $true "$($package.DefinitionName) version $($package.Version)"

    # The signature: a key of the profile that sets the channel for this version (Manual, or Direct for custom steps).
    $verification = Get-SqlWizardVerificationProfile -Context $Context -DefinitionVersionId $package.DefinitionVersionId
    $test.ProfileName = $verification.ProfileName
    $matchedKey = $null
    if (-not $verification.ProfileId) {
        & $set 'Signature' $false "No profile of version $($package.Version) sets a verification channel, so no key signs its results. Set Manual upload or Direct on the card Verification of a profile and create a key."
    }
    elseif ($signature -notmatch '^HMACSHA256:([0-9a-fA-F]{64})$') {
        & $set 'Signature' $false 'The file is unsigned: the run host has no key in the secret SqlWizardResultKey. Store the key PSU showed and run -CheckOnly again.'
    }
    else {
        $signatureBytes = [System.Convert]::FromHexString($Matches[1])
        $bodyBytes = [System.Text.Encoding]::UTF8.GetBytes($test.BodyText)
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
                $test.KeyId = $matchedKey.KeyId
                & $set 'Signature' $true "Key $($matchedKey.KeyId) of $($verification.ProfileName)"
            }
            else {
                & $set 'Signature' $false "The signature matches no key of $($verification.ProfileName) that PSU holds: the file was changed, or it was signed with another key."
            }
        }
    }
    if ($matchedKey) {
        $test.Key = $matchedKey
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

    # The nonce, over both kinds of file, and the age.
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $seen = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Nonce = [string]$body['nonce'] } -CommandText 'SELECT UploadedAt, UploadedBy FROM CheckResult WHERE Nonce = $Nonce UNION ALL SELECT UploadedAt, UploadedBy FROM InventoryUpload WHERE Nonce = $Nonce;')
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
    $test
}
