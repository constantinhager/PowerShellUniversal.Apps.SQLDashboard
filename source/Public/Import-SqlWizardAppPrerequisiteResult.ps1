function Import-SqlWizardAppPrerequisiteResult {
    <#
    .SYNOPSIS
        Checks and applies an uploaded result file of -CheckOnly for the signed-in user.

    .DESCRIPTION
        Called from Upload result on Customer > Requests; the user comes
        from the app's $User and $Roles, never from a parameter. Anyone who
        sees a request of the package's definition may upload (phase 2 plan
        P53): the signature, not the uploader, is the proof. Returns
        Accepted, each check with its outcome, and the status change of
        each request; a refused file changes nothing (spec V3).

    .PARAMETER Content
        Text of the uploaded result file, at most 1 MB.

    .PARAMETER FileName
        Name of the uploaded file, shown with the result and stored when accepted.

    .EXAMPLE
        Import-SqlWizardAppPrerequisiteResult -Content (Get-Content -LiteralPath $path -Raw) -FileName 'prerequisites-20261226-104012.json'

        Returns the checks and, when accepted, the requests that changed.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $Content,

        [Parameter()]
        [ValidateLength(1, 260)]
        [string]
        $FileName = 'result.json'
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    Import-SqlWizardPrerequisiteResult -Context $context -Content $Content -FileName $FileName
}
