function Get-SqlWizardRequestKey {
    <#
    .SYNOPSIS
        Returns the key and the canonical objects that identify an owner team request.

    .DESCRIPTION
        Phase 2 plan P48: a request is the same request in another version
        when its team (case-insensitive), its step, its title, and its
        details are the same. Objects is the canonical JSON of title and
        details, as PrerequisiteRequest stores it; Key is the lowercase
        SHA-256 of team, step, and Objects. Sync-SqlWizardPrerequisiteRequest
        and Compare-SqlWizardPrerequisiteRequest both use it.

    .PARAMETER Request
        A request from Get-SqlWizardOwnerTeamRequest, with Team, Step,
        Title, and Details.

    .EXAMPLE
        Get-SqlWizardRequestKey -Request $request

        Returns Key and Objects of the request.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [System.Object]
        $Request
    )

    $details = [string[]]@($Request.Details | Where-Object -FilterScript { $_ })
    $objects = ConvertTo-SqlWizardCanonicalJson -Value ([ordered]@{ title = [string]$Request.Title; details = $details })
    $keyText = "$(([string]$Request.Team).ToUpperInvariant())|$($Request.Step)|$objects"
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $key = [System.Convert]::ToHexString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($keyText))).ToLowerInvariant()
    }
    finally {
        $sha.Dispose()
    }
    [pscustomobject]@{
        PSTypeName = 'SqlWizard.RequestKey'
        Key        = $key
        Objects    = $objects
    }
}
