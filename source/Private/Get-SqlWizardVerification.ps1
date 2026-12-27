function Get-SqlWizardVerification {
    <#
    .SYNOPSIS
        Returns the verification channel of an install definition and its last direct check.

    .DESCRIPTION
        Phase 2 WP16 slice 3, mockup 8-4: step 10 shows the channel of the
        latest saved version, the profile that sets it, when the direct
        check last ran and by whom (the PSU schedule or a user), and when
        the schedule runs next (every 15 minutes). The caller needs read
        access to the definition; otherwise it is reported as not found.

    .PARAMETER Context
        Data context from New-SqlWizardDataContext.

    .PARAMETER DefinitionId
        ID of the install definition.

    .PARAMETER Now
        Moment the next scheduled check is counted from; defaults to the current UTC time.

    .EXAMPLE
        Get-SqlWizardVerification -Context $context -DefinitionId $definition.Id

        Returns Channel Direct, ProfileName 'Environment Prod', LastRunAt, LastRunBy, and NextRunAt.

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
        [ValidateNotNullOrEmpty()]
        [string]
        $DefinitionId,

        [Parameter()]
        [datetime]
        $Now = [datetime]::UtcNow
    )

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        if (-not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -ItemType Definition -Id $DefinitionId -Permission Read)) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Install definition '$DefinitionId' was not found.")
        }
        $versionId = Invoke-SqlWizardQuery -Connection $connection -As Scalar -Parameter @{ DefinitionId = $DefinitionId } -CommandText 'SELECT Id FROM DefinitionVersion WHERE DefinitionId = $DefinitionId ORDER BY Version DESC LIMIT 1;'
        $run = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ DefinitionId = $DefinitionId } -CommandText 'SELECT Trigger, UserName, FinishedAt, Checked, Changed, Error FROM VerificationRun WHERE DefinitionId IS NULL OR DefinitionId = $DefinitionId ORDER BY FinishedAt DESC LIMIT 1;')
        $directCount = [int](Invoke-SqlWizardQuery -Connection $connection -As Scalar -Parameter @{ DefinitionId = $DefinitionId } -CommandText "SELECT COUNT(*) FROM PrerequisiteRequest WHERE DefinitionId = `$DefinitionId AND CheckData IS NOT NULL AND Status <> 'Cancelled';")
    }
    finally {
        $connection.Dispose()
    }

    $verification = if ($versionId) { Get-SqlWizardVerificationProfile -Context $Context -DefinitionVersionId ([string]$versionId) } else { [pscustomobject]@{ Channel = 'Manual'; ProfileName = '' } }
    $Now = $Now.ToUniversalTime()
    $next = [datetime]::new($Now.Year, $Now.Month, $Now.Day, $Now.Hour, 0, 0, [System.DateTimeKind]::Utc).AddMinutes(15 * ([Math]::Floor($Now.Minute / 15) + 1))
    [pscustomobject]@{
        PSTypeName     = 'SqlWizard.Verification'
        DefinitionId   = $DefinitionId
        HasVersion     = [bool]$versionId
        Channel        = [string]$verification.Channel
        ProfileName    = [string]$verification.ProfileName
        DirectRequests = $directCount
        LastRunAt      = if ($run.Count -gt 0) { [datetime]::Parse($run[0].FinishedAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime() } else { $null }
        LastRunBy      = if ($run.Count -eq 0) { '' } elseif ($run[0].Trigger -ceq 'Schedule') { 'the schedule' } else { [string]$run[0].UserName }
        LastRunError   = if ($run.Count -gt 0) { [string]$run[0].Error } else { '' }
        NextRunAt      = if ($verification.Channel -ceq 'Direct') { $next } else { $null }
    }
}
