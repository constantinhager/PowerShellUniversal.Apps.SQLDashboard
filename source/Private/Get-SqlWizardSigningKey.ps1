function Get-SqlWizardSigningKey {
    <#
    .SYNOPSIS
        Returns the signing keys of a profile, or the keys that expire soon.

    .DESCRIPTION
        Phase 2 plan P24 and P51: the profile that sets the manual
        verification channel owns the keys its run hosts sign check results
        with. Returns the metadata of each key, never the key itself: when it
        was created and by whom, when it expires, until when PSU accepts it,
        the days left, and the status Active, Retiring (an older key after a
        rotation, accepted for 7 more days at most), Expired, or Revoked.
        Warning is true for an active key with 14 days or less left when the
        profile has no active key with more days left. With -ProfileId the
        caller needs a role for the profile's customer; without it the
        function returns the keys with a warning of every customer the
        caller administers, for the start page.

    .PARAMETER Context
        Data context of the caller, from New-SqlWizardDataContext.

    .PARAMETER ProfileId
        ID of the profile whose keys to return, newest first.

    .PARAMETER KeyId
        ID of one key, such as k-7C2E91, to return with its customer.

    .PARAMETER Now
        Point in time the status and the days left refer to; the current
        UTC time by default, set by the tests.

    .EXAMPLE
        Get-SqlWizardSigningKey -Context $context -ProfileId $prod.Id

        Returns the keys of the profile Environment Prod.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(DefaultParameterSetName = 'Warning')]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter(Mandatory, ParameterSetName = 'Profile')]
        [ValidateNotNullOrEmpty()]
        [string]
        $ProfileId,

        [Parameter(Mandatory, ParameterSetName = 'Key')]
        [ValidateNotNullOrEmpty()]
        [string]
        $KeyId,

        [Parameter()]
        [datetime]
        $Now = [datetime]::UtcNow
    )

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $access = if ($PSCmdlet.ParameterSetName -eq 'Warning') {
            Get-SqlWizardCustomerAccess -Context $Context -Connection $connection -Administered
        }
        else {
            Get-SqlWizardCustomerAccess -Context $Context -Connection $connection
        }
        $rows = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ ProfileId = $(if ($ProfileId) { $ProfileId } else { $null }); KeyId = $(if ($KeyId) { $KeyId } else { $null }) } -CommandText @'
SELECT k.KeyId, k.ProfileId, k.SecretName, k.CreatedAt, k.CreatedBy, k.ExpiresAt, k.AcceptedUntil, k.RevokedAt, k.RevokedBy,
       p.Name AS ProfileName, l.Name AS LayerName, l.CustomerId, c.Name AS CustomerName
FROM SigningKey k
JOIN Profile p ON p.Id = k.ProfileId
JOIN ProfileLayer l ON l.Id = p.LayerId
JOIN Customer c ON c.Id = l.CustomerId
WHERE ($ProfileId IS NULL OR k.ProfileId = $ProfileId) AND ($KeyId IS NULL OR k.KeyId = $KeyId)
ORDER BY k.CreatedAt DESC, k.KeyId;
'@)
    }
    finally {
        $connection.Dispose()
    }

    $keys = @(foreach ($row in $rows | Where-Object -FilterScript { $access.ContainsKey($_.CustomerId) }) {
            $expiresAt = [datetime]::Parse($row.ExpiresAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()
            $acceptedUntil = [datetime]::Parse($row.AcceptedUntil, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()
            $status = if ($row.RevokedAt) { 'Revoked' } elseif ($Now -ge $acceptedUntil) { 'Expired' } elseif ($acceptedUntil -lt $expiresAt) { 'Retiring' } else { 'Active' }
            [pscustomobject]@{
                PSTypeName    = 'SqlWizard.SigningKey'
                KeyId         = $row.KeyId
                ProfileId     = $row.ProfileId
                ProfileName   = $row.ProfileName
                LayerName     = $row.LayerName
                CustomerId    = $row.CustomerId
                CustomerName  = $row.CustomerName
                SecretName    = $row.SecretName
                CreatedAt     = [datetime]::Parse($row.CreatedAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()
                CreatedBy     = $row.CreatedBy
                ExpiresAt     = $expiresAt
                AcceptedUntil = $acceptedUntil
                RevokedAt     = if ($row.RevokedAt) { [datetime]::Parse($row.RevokedAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime() } else { $null }
                RevokedBy     = $row.RevokedBy
                Status        = $status
                Accepted      = $status -in 'Active', 'Retiring'
                DaysLeft      = if ($status -in 'Active', 'Retiring') { [int][Math]::Ceiling(($acceptedUntil - $Now).TotalDays) } else { 0 }
                Warning       = $false
            }
        })
    foreach ($key in $keys | Where-Object -Property Status -EQ 'Active') {
        $longer = @($keys | Where-Object -FilterScript { $_.ProfileId -eq $key.ProfileId -and $_.Status -eq 'Active' -and $_.DaysLeft -gt 14 })
        $key.Warning = $key.DaysLeft -le 14 -and $longer.Count -eq 0
    }
    if ($PSCmdlet.ParameterSetName -eq 'Warning') {
        $keys = @($keys | Where-Object -Property Warning)
    }
    $keys | ForEach-Object -Process { $_ }
}
