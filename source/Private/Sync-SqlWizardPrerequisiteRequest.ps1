function Sync-SqlWizardPrerequisiteRequest {
    <#
    .SYNOPSIS
        Stores the owner team requests of a generated package and carries or cancels the earlier ones.

    .DESCRIPTION
        Phase 2 plan P47 and P48. Called by New-SqlWizardPackage after the
        package record exists. Each Handoff request is identified by its
        team, step, title, and details (Get-SqlWizardRequestKey). A request the
        definition has already, from this version or an older one, moves
        to this version and package with its status and timeline; a new one
        is stored as Sent with the events Created and Sent. An open request
        (Created, Sent, Checking, CheckFailed) of this version or an older
        one that the package no longer has is cancelled; done requests
        (Verified, Attested) stay as they are, and a request of a newer
        version is left alone. Generating the same package again changes
        nothing, except that it stores the check data of a built-in request
        (WP16 slice 3), which the direct channel checks against AD. Returns
        the requests of the package.

    .PARAMETER Context
        Data context of the caller, from New-SqlWizardDataContext.

    .PARAMETER DefinitionVersionId
        ID of the definition version the package was generated from.

    .PARAMETER PackageId
        ID of the generated package.

    .PARAMETER Request
        Requests from Get-SqlWizardOwnerTeamRequest; only Handoff counts.

    .EXAMPLE
        Sync-SqlWizardPrerequisiteRequest -Context $context -DefinitionVersionId $version.Id -PackageId $package.Id -Request $requests

        Stores the gMSA and SPN requests of the AD team for the package.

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
        $DefinitionVersionId,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $PackageId,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Request
    )

    $wanted = [ordered]@{}
    foreach ($item in @($Request | Where-Object -FilterScript { $_ -and $_.Mode -ceq 'Handoff' })) {
        $details = [string[]]@($item.Details | Where-Object -FilterScript { $_ })
        $identity = Get-SqlWizardRequestKey -Request $item
        $key = $identity.Key
        $objects = $identity.Objects
        if ($wanted.Contains($key)) {
            continue
        }
        $markdown = [System.Text.StringBuilder]::new()
        $null = $markdown.AppendLine("### $($item.Title)")
        $null = $markdown.AppendLine()
        foreach ($detail in $details) {
            $null = $markdown.AppendLine("- $detail")
        }
        if ($details.Count -gt 0) {
            $null = $markdown.AppendLine()
        }
        $null = $markdown.AppendLine("Step $($item.Step)$(if ($item.Origin) { ", Handoff from the profile $($item.Origin)" }).")
        $wanted[$key] = @{
            Team     = [string]$item.Team
            Step     = [string]$item.Step
            Title    = [string]$item.Title
            Objects  = $objects
            Markdown = $markdown.ToString().TrimEnd()
            Script   = [string]$item.Script
            Check    = if ($item.PSObject.Properties['Check'] -and $item.Check) { ConvertTo-Json -InputObject $item.Check -Depth 4 -Compress } else { $null }
        }
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $package = Invoke-SqlWizardQuery -Connection $connection -Parameter @{ PackageId = $PackageId; VersionId = $DefinitionVersionId } -CommandText @'
SELECT p.FilePath, v.Version, v.DefinitionId, d.CustomerId
FROM Package p
JOIN DefinitionVersion v ON v.Id = p.DefinitionVersionId
JOIN InstallDefinition d ON d.Id = v.DefinitionId
WHERE p.Id = $PackageId AND v.Id = $VersionId;
'@
        if (-not $package) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Package '$PackageId' of definition version '$DefinitionVersionId' was not found.")
        }
        $version = [int]$package.Version
        $packageName = [System.IO.Path]::GetFileName([string]$package.FilePath)
        $teams = @{}
        foreach ($team in @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ CustomerId = $package.CustomerId } -CommandText 'SELECT Id, Name FROM OwnerTeam WHERE CustomerId = $CustomerId;')) {
            $teams[([string]$team.Name).ToUpperInvariant()] = [string]$team.Id
        }
        $existing = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ DefinitionId = $package.DefinitionId } -CommandText @'
SELECT r.Id, r.RequestKey, r.Status, r.PackageId, r.OwnerTeamId, v.Version
FROM PrerequisiteRequest r
JOIN DefinitionVersion v ON v.Id = r.DefinitionVersionId
WHERE r.DefinitionId = $DefinitionId AND r.Status <> 'Cancelled'
ORDER BY v.Version DESC, r.CreatedAt DESC;
'@)

        $now = [datetime]::UtcNow
        $tick = [ref]0
        # Events of one generation keep their order through a distinct time each.
        $addEvent = {
            param ([string]$RequestId, [string]$Status, [string]$Message)
            $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{
                Id = [guid]::NewGuid().ToString(); RequestId = $RequestId; At = $now.AddTicks($tick.Value++).ToString('o'); Source = $Context.UserName; Status = $Status; Message = $Message
            } -CommandText 'INSERT INTO RequestEvent (Id, RequestId, At, Source, Status, Message) VALUES ($Id, $RequestId, $At, $Source, $Status, $Message);'
        }

        $transaction = $connection.BeginTransaction()
        try {
            $matched = [System.Collections.Generic.HashSet[string]]::new()
            foreach ($key in $wanted.Keys) {
                $item = $wanted[$key]
                $teamId = $teams[$item.Team.ToUpperInvariant()]
                $previous = $existing | Where-Object -FilterScript { $_.RequestKey -ceq $key } | Select-Object -First 1
                if ($previous) {
                    $null = $matched.Add([string]$previous.Id)
                    if ([int]$previous.Version -gt $version) {
                        continue
                    }
                    if ($previous.PackageId -eq $PackageId) {
                        # The same package again: only fill the check data a request stored before WP16 slice 3 lacks.
                        $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{ Id = $previous.Id; Check = $item.Check } -CommandText 'UPDATE PrerequisiteRequest SET CheckData = $Check WHERE Id = $Id AND CheckData IS NOT $Check;'
                        continue
                    }
                    $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{
                        Id = $previous.Id; VersionId = $DefinitionVersionId; PackageId = $PackageId; TeamId = $(if ($teamId) { $teamId } else { $previous.OwnerTeamId }); Title = $item.Title; Objects = $item.Objects; Markdown = $item.Markdown; Script = $item.Script; Check = $item.Check; Now = $now.ToString('o')
                    } -CommandText 'UPDATE PrerequisiteRequest SET DefinitionVersionId = $VersionId, PackageId = $PackageId, OwnerTeamId = $TeamId, Title = $Title, Objects = $Objects, Markdown = $Markdown, Script = $Script, CheckData = $Check, UpdatedAt = $Now WHERE Id = $Id;'
                    $message = if ([int]$previous.Version -lt $version) { "Carried to version $version, package $packageName generated by $($Context.UserName)" } else { "Package $packageName generated by $($Context.UserName)" }
                    & $addEvent $previous.Id '' $message
                    continue
                }
                $requestId = [guid]::NewGuid().ToString()
                $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{
                    Id = $requestId; DefinitionId = $package.DefinitionId; VersionId = $DefinitionVersionId; PackageId = $PackageId; TeamId = $teamId; TeamName = $item.Team; Step = $item.Step; Key = $key; Title = $item.Title; Objects = $item.Objects; Markdown = $item.Markdown; Script = $item.Script; Check = $item.Check; Now = $now.ToString('o')
                } -CommandText @'
INSERT INTO PrerequisiteRequest (Id, DefinitionId, DefinitionVersionId, PackageId, OwnerTeamId, TeamName, StepName, Status, RequestKey, Title, Objects, Markdown, Script, CheckData, CreatedAt, UpdatedAt)
VALUES ($Id, $DefinitionId, $VersionId, $PackageId, $TeamId, $TeamName, $Step, 'Sent', $Key, $Title, $Objects, $Markdown, $Script, $Check, $Now, $Now);
'@
                & $addEvent $requestId 'Created' "Created with version $version by $($Context.UserName)"
                & $addEvent $requestId 'Sent' "Package $packageName generated by $($Context.UserName)"
            }

            foreach ($stale in @($existing | Where-Object -FilterScript { -not $matched.Contains([string]$_.Id) -and $_.Status -cin 'Created', 'Sent', 'Checking', 'CheckFailed' -and [int]$_.Version -le $version })) {
                $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{ Id = $stale.Id; Now = $now.ToString('o') } -CommandText "UPDATE PrerequisiteRequest SET Status = 'Cancelled', UpdatedAt = `$Now WHERE Id = `$Id;"
                & $addEvent $stale.Id 'Cancelled' "Cancelled: version $version no longer needs it (package $packageName generated by $($Context.UserName))"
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

        if ($tick.Value -gt 0) {
            Write-PSFMessage -Level Verbose -Message "$($Context.UserName) generated package ${PackageId}: $($wanted.Count) owner team request(s), $($tick.Value) request event(s)." -Tag 'Request', 'Audit' -Data @{ PackageId = $PackageId; DefinitionVersionId = $DefinitionVersionId; UserName = $Context.UserName }
        }
        @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ PackageId = $PackageId } -CommandText 'SELECT Id, TeamName, StepName, Status, Title FROM PrerequisiteRequest WHERE PackageId = $PackageId ORDER BY TeamName, CreatedAt;') | ForEach-Object -Process {
            [pscustomobject]@{
                PSTypeName = 'SqlWizard.PrerequisiteRequestSummary'
                Id         = [string]$_.Id
                TeamName   = [string]$_.TeamName
                StepName   = [string]$_.StepName
                Status     = [string]$_.Status
                Title      = [string]$_.Title
            }
        }
    }
    finally {
        $connection.Dispose()
    }
}
