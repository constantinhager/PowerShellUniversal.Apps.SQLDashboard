function Get-SqlWizardSsmsLatest {
    <#
    .SYNOPSIS
        Asks Microsoft for the current SSMS version of the release channel.

    .DESCRIPTION
        Reads the release channel manifest of SSMS 22 (setting
        SqlInstallWizard.Ssms.ChannelUri) and returns the version it names in
        info.productDisplayVersion, for example 22.13.2, and the build in
        info.buildVersion; or the reason Microsoft gave no answer. An answer
        is kept for an hour and a failure for ten minutes.

    .PARAMETER Force
        Asks Microsoft even when a kept answer is still valid.

    .EXAMPLE
        (Get-SqlWizardSsmsLatest).Version

        Returns the current SSMS 22 version.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [switch]
        $Force
    )

    $kept = $script:SqlWizardSsmsLatest
    if (-not $Force -and $kept -and $kept.ValidUntil -gt [datetime]::UtcNow) {
        return $kept.Result
    }

    $uri = [string](Get-PSFConfigValue -FullName 'SqlInstallWizard.Ssms.ChannelUri')
    try {
        $response = Invoke-WebRequest -Uri $uri -UseBasicParsing -TimeoutSec 15 -ErrorAction Stop
        $content = if ($response.Content -is [byte[]]) { [System.Text.Encoding]::UTF8.GetString($response.Content) } else { [string]$response.Content }
        $info = ($content | ConvertFrom-Json).info
        $version = $null
        if (-not [version]::TryParse([string]$info.productDisplayVersion, [ref]$version)) {
            throw "The channel manifest names no version."
        }
        $result = [pscustomobject]@{
            Version      = $version.ToString()
            BuildVersion = [string]$info.buildVersion
            Error        = $null
        }
        $validFor = [timespan]::FromHours(1)
    }
    catch {
        $result = [pscustomobject]@{
            Version      = $null
            BuildVersion = $null
            Error        = "The PSU host could not read the SSMS release channel ($uri): $($_.Exception.Message)"
        }
        $validFor = [timespan]::FromMinutes(10)
    }
    $script:SqlWizardSsmsLatest = @{ Result = $result; ValidUntil = [datetime]::UtcNow + $validFor }
    $result
}
