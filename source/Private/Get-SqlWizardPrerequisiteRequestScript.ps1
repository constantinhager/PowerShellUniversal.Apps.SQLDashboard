function Get-SqlWizardPrerequisiteRequestScript {
    <#
    .SYNOPSIS
        Returns Request-<Team>.ps1 for a request: every open request of its team and definition version.

    .DESCRIPTION
        Phase 2 WP15, Customer > Requests. Renders the same script as the
        package's prerequisites/Request-<Team>.ps1 with
        Get-SqlWizardRequestFile, from the open requests of the request's
        team in its definition version that the caller sees; a request that
        is no longer open gives a script with only itself. Each request in
        the script gets the timeline event "Request-<Team>.ps1 downloaded".
        A request the caller does not see gives the error of an unknown ID;
        requests without commands give an error, because the team does them
        by hand from the description.

    .PARAMETER Context
        Data context of the caller, from New-SqlWizardDataContext.

    .PARAMETER Id
        ID of the request the download starts from.

    .EXAMPLE
        Get-SqlWizardPrerequisiteRequestScript -Context $context -Id $request.Id

        Returns FileName Request-AD.ps1 and its Content.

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
        $Id
    )

    $request = Get-SqlWizardPrerequisiteRequest -Context $Context -Id $Id
    if (-not $request) {
        throw [System.Management.Automation.ItemNotFoundException]::new("Request '$Id' was not found.")
    }
    $included = if ($request.Open) {
        @(Get-SqlWizardPrerequisiteRequest -Context $Context -DefinitionVersionId $request.DefinitionVersionId -Status Open | Where-Object -FilterScript { $_.TeamName -eq $request.TeamName })
    }
    else {
        @($request)
    }
    $items = @($included | ForEach-Object -Process {
            [pscustomobject]@{ Team = $_.TeamName; Step = $_.StepName; Mode = 'Handoff'; Origin = ''; Title = $_.Title; Details = $_.Details; Script = $(if ($_.Script) { $_.Script }) }
        })
    $file = @(Get-SqlWizardRequestFile -Request $items -DefinitionName $request.DefinitionName -Version $request.Version -CustomerName $request.CustomerName) |
        Where-Object -FilterScript { $_.RelativePath -like 'prerequisites/Request-*.ps1' } | Select-Object -First 1
    if (-not $file) {
        throw [System.InvalidOperationException]::new("The $($request.TeamName) requests of $($request.DefinitionName) version $($request.Version) have no commands; the team does them from the description.")
    }
    $fileName = [System.IO.Path]::GetFileName($file.RelativePath)

    $now = [datetime]::UtcNow
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $tick = 0
        foreach ($item in $included) {
            $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{
                EventId = [guid]::NewGuid().ToString(); Id = $item.Id; At = $now.AddTicks($tick++).ToString('o'); Source = $Context.UserName; Message = "$fileName downloaded by $($Context.UserName)"
            } -CommandText "INSERT INTO RequestEvent (Id, RequestId, At, Source, Status, Message) VALUES (`$EventId, `$Id, `$At, `$Source, '', `$Message);"
        }
    }
    finally {
        $connection.Dispose()
    }
    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) downloaded $fileName with $($included.Count) request(s) of definition version $($request.DefinitionVersionId)." -Tag 'Request', 'Audit' -Data @{ RequestId = $Id; UserName = $Context.UserName }
    [pscustomobject]@{
        PSTypeName = 'SqlWizard.RequestScript'
        FileName   = $fileName
        Content    = $file.Content
    }
}
