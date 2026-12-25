function Complete-SqlWizardPrerequisiteRequest {
    <#
    .SYNOPSIS
        Marks an open prerequisite request done, which sets the status Attested.

    .DESCRIPTION
        Phase 2 plan P50. A member of the request's owner team, the
        customer's Admin, or an Administrator says the team has done the
        request. Until a verification channel exists (WP16) the status
        becomes Attested; the package's prerequisites stage still checks it
        before it changes anything. The optional note goes into the
        timeline. A request the caller does not see gives the error of an
        unknown ID; one that is not open is refused.

    .PARAMETER Context
        Data context of the caller, from New-SqlWizardDataContext.

    .PARAMETER Id
        ID of the prerequisite request to mark done.

    .PARAMETER Note
        Optional note for the timeline, at most 500 characters.

    .EXAMPLE
        Complete-SqlWizardPrerequisiteRequest -Context $context -Id $request.Id -Note 'Created with Request-AD.ps1, change CHG-4711.' -Confirm:$false

        Sets the request Attested and returns it.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Id,

        [Parameter()]
        [AllowEmptyString()]
        [ValidateLength(0, 500)]
        [string]
        $Note = ''
    )

    $request = Get-SqlWizardPrerequisiteRequest -Context $Context -Id $Id
    if (-not $request) {
        throw [System.Management.Automation.ItemNotFoundException]::new("Request '$Id' was not found.")
    }
    if (-not $request.Open) {
        throw [System.InvalidOperationException]::new("The request '$($request.Title)' is $($request.Status); only an open request is marked done.")
    }
    if (-not $request.CanMarkDone) {
        Write-PSFMessage -Level Warning -Message "$($Context.UserName) may not mark request $Id done." -Tag 'Request', 'Denied' -Data @{ RequestId = $Id; UserName = $Context.UserName }
        throw [System.UnauthorizedAccessException]::new('Only a member of the request''s team, the customer''s Admin, or an Administrator marks a request done.')
    }
    if (-not $PSCmdlet.ShouldProcess($request.Title, 'Mark done')) {
        return
    }

    $note = ($Note -replace '\s+', ' ').Trim()
    $message = "Marked done by $($Context.UserName)$(if ($note) { ": $note" })"
    $now = [datetime]::UtcNow.ToString('o')
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $transaction = $connection.BeginTransaction()
        try {
            $changed = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{ Id = $Id; Now = $now } -CommandText "UPDATE PrerequisiteRequest SET Status = 'Attested', UpdatedAt = `$Now WHERE Id = `$Id AND Status IN ('Created', 'Sent', 'Checking', 'CheckFailed');"
            if ($changed -ne 1) {
                throw [System.InvalidOperationException]::new("The request '$($request.Title)' changed meanwhile; reload it.")
            }
            $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{ EventId = [guid]::NewGuid().ToString(); Id = $Id; Now = $now; Source = $Context.UserName; Message = $message } -CommandText "INSERT INTO RequestEvent (Id, RequestId, At, Source, Status, Message) VALUES (`$EventId, `$Id, `$Now, `$Source, 'Attested', `$Message);"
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
    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) marked request $Id ($($request.Title)) done." -Tag 'Request', 'Audit' -Data @{ RequestId = $Id; UserName = $Context.UserName }
    Get-SqlWizardPrerequisiteRequest -Context $Context -Id $Id
}
