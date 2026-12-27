function Get-SqlWizardRequestFile {
    <#
    .SYNOPSIS
        Renders prerequisites/requests.md and one Request-<Team>.ps1 per team from the owner team requests.

    .DESCRIPTION
        Plan P46. requests.md has one section per team with its numbered
        requests in plain language; Request-<Team>.ps1 holds the commands
        of the team's requests, which the team reviews and runs with its
        own rights; -WhatIf lists what they would change, and they change
        only what is missing, so they can run twice. A team gets a script
        only when one of its requests has commands. requests.json lists each
        request's key, team, step, and title, so the signed result of
        -CheckOnly names the requests the way PSU stores them (plan P52).
        The files hold no time,
        user, or machine data, so the same version always renders the same
        bytes. Returns nothing when no request is in the mode Handoff.

    .PARAMETER Request
        Requests from Get-SqlWizardOwnerTeamRequest; only Handoff counts.

    .PARAMETER DefinitionName
        Name of the install definition.

    .PARAMETER Version
        Version number of the definition.

    .PARAMETER CustomerName
        Name of the customer the definition belongs to.

    .EXAMPLE
        Get-SqlWizardRequestFile -Request $requests -DefinitionName 'SQL-PRD-ERP-01' -Version 3 -CustomerName 'Contoso'

        Returns prerequisites/requests.md, prerequisites/requests.json, and prerequisites/Request-AD.ps1 with their text.
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Request,

        [Parameter(Mandatory)]
        [string]
        $DefinitionName,

        [Parameter(Mandatory)]
        [int]
        $Version,

        [Parameter(Mandatory)]
        [string]
        $CustomerName
    )

    $handoff = @($Request | Where-Object -FilterScript { $_ -and $_.Mode -ceq 'Handoff' })
    if ($handoff.Count -eq 0) {
        return
    }
    $teams = [string[]]@($handoff | ForEach-Object -Process { $_.Team } | Sort-Object -Unique)
    $scriptName = { param ([string]$Team) "Request-$($Team -replace '[^A-Za-z0-9]', '').ps1" }

    $markdown = [System.Text.StringBuilder]::new()
    $null = $markdown.AppendLine("# Requests for $DefinitionName, version $Version")
    $null = $markdown.AppendLine()
    $null = $markdown.AppendLine("Customer: $CustomerName")
    $null = $markdown.AppendLine()
    $null = $markdown.AppendLine('The SQL team installs SQL Server with this package. Before it changes anything, the run checks the requests below and stops until every one is done.')
    foreach ($team in $teams) {
        $teamRequests = @($handoff | Where-Object -FilterScript { $_.Team -ceq $team })
        $null = $markdown.AppendLine()
        $null = $markdown.AppendLine("## $team team")
        $null = $markdown.AppendLine()
        if (@($teamRequests | Where-Object -FilterScript { $_.Script }).Count -gt 0) {
            $null = $markdown.AppendLine("Script: ``$(& $scriptName $team)``. Review it and run it with your own rights; it changes only what is missing and can run twice. With -WhatIf it lists what it would change.")
            $null = $markdown.AppendLine()
        }
        $number = 0
        foreach ($teamRequest in $teamRequests) {
            $number++
            $null = $markdown.AppendLine("### $number. $($teamRequest.Title)")
            $null = $markdown.AppendLine()
            if ($teamRequest.Details.Count -gt 0) {
                foreach ($detail in $teamRequest.Details) {
                    $null = $markdown.AppendLine("- $detail")
                }
                $null = $markdown.AppendLine()
            }
            $null = $markdown.AppendLine("Step $($teamRequest.Step)$(if ($teamRequest.Origin) { ", Handoff from the profile $($teamRequest.Origin)" }).")
            $null = $markdown.AppendLine()
        }
        $null = $markdown.AppendLine('When done, tell the SQL team; the run checks it.')
    }
    [pscustomobject]@{
        PSTypeName   = 'SqlWizard.RequestFile'
        RelativePath = 'prerequisites/requests.md'
        Content      = $markdown.ToString() -replace '\r?\n', "`r`n"
    }
    # Plan P52: the signed result of -CheckOnly names each request by the key PSU stores.
    $index = @(foreach ($handoffRequest in $handoff) {
            [ordered]@{
                requestKey = (Get-SqlWizardRequestKey -Request $handoffRequest).Key
                team       = [string]$handoffRequest.Team
                step       = [string]$handoffRequest.Step
                title      = [string]$handoffRequest.Title
            }
        })
    [pscustomobject]@{
        PSTypeName   = 'SqlWizard.RequestFile'
        RelativePath = 'prerequisites/requests.json'
        Content      = (ConvertTo-Json -InputObject $index -Depth 4) -replace '\r?\n', "`r`n"
    }

    foreach ($team in $teams) {
        $scripted = @($handoff | Where-Object -FilterScript { $_.Team -ceq $team -and $_.Script })
        if ($scripted.Count -eq 0) {
            continue
        }
        $usesAd = @($scripted | Where-Object -FilterScript { $_.Step -cin 'GmsaAccount', 'Spn' }).Count -gt 0
        $lines = [System.Collections.Generic.List[string]]::new()
        if ($usesAd) {
            $lines.Add('#Requires -Modules ActiveDirectory')
        }
        $lines.Add('<#')
        $lines.Add('.SYNOPSIS')
        $lines.Add("    Requests of the $team team for $DefinitionName, version $Version.")
        $lines.Add('')
        $lines.Add('.DESCRIPTION')
        $lines.Add('    Review the commands, then run them with your own rights. They change')
        $lines.Add('    only what is missing and can run twice; -WhatIf lists the changes.')
        $lines.Add('    prerequisites/requests.md describes each request.')
        $lines.Add('#>')
        $lines.Add('[CmdletBinding(SupportsShouldProcess)]')
        $lines.Add('param ()')
        $lines.Add('')
        $lines.Add("`$ErrorActionPreference = 'Stop'")
        $number = 0
        foreach ($teamRequest in @($handoff | Where-Object -FilterScript { $_.Team -ceq $team })) {
            $number++
            if (-not $teamRequest.Script) {
                continue
            }
            $lines.Add('')
            $lines.Add("# $number. $($teamRequest.Title -replace '[\r\n]+', ' ')")
            foreach ($line in ($teamRequest.Script -split "`r?`n")) {
                $lines.Add($line)
            }
        }
        [pscustomobject]@{
            PSTypeName   = 'SqlWizard.RequestFile'
            RelativePath = "prerequisites/$(& $scriptName $team)"
            Content      = ($lines -join "`r`n") + "`r`n"
        }
    }
}
