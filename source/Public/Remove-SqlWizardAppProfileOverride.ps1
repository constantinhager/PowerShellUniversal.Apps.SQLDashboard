function Remove-SqlWizardAppProfileOverride {
    <#
    .SYNOPSIS
        Removes the definition's own values for settings that a chosen profile sets.

    .DESCRIPTION
        Called from step 1 of the wizard; the user comes from the app's $User
        and $Roles, never from a parameter. What a chosen profile sets always
        wins over the definition (phase 2 plan P33, decision 2026-12-20), so
        a value the definition stored before, such as tcpPort 1433 under a
        profile with 5000, has no effect but would come back if the profile
        were no longer chosen. This removes those values from the user's
        draft, which keeps the profile choice and the current step; the next
        saved version then holds only the definition's own settings. Nothing
        is removed without this call. Needs the Author permission on the
        definition's customer. Returns the names of the removed answers.

    .PARAMETER DefinitionId
        ID of the install definition whose draft is cleaned up.

    .EXAMPLE
        Remove-SqlWizardAppProfileOverride -DefinitionId $DefinitionId -Confirm:$false

        Removes, for example, tcpPort and installSsms from the draft when the chosen profile Prod sets both.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $DefinitionId
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $state = Get-SqlWizardDraftState -Context $context -DefinitionId $DefinitionId
    if ($state.Permission -ne 'Author') {
        throw [System.UnauthorizedAccessException]::new("You can view install definition $($state.Definition.Name), but only an Author of its customer can change it.")
    }

    $removed = @($state.ProfileAnswers | Where-Object -FilterScript { $_.Overridden } | ForEach-Object -Process { $_.Name })
    if ($removed.Count -eq 0 -or -not $PSCmdlet.ShouldProcess($state.Definition.Name, "Remove the own values of $($removed -join ', ')")) {
        return
    }

    $answers = @{}
    foreach ($name in @($state.Answers.Keys)) {
        if ($name -cnotin $removed) {
            $answers[$name] = $state.Answers[$name]
        }
    }
    $document = @{
        topology   = $state.Topology
        sqlVersion = $state.SqlVersion
        nodes      = @($state.Nodes)
        answers    = $answers
        profiles   = @($state.ProfileIds)
    }
    Set-SqlWizardDefinitionDraft -Context $context -DefinitionId $DefinitionId -CurrentStep $state.CurrentStep -Answers $document -Confirm:$false
    foreach ($name in $removed) {
        $name
    }
}
