function Save-SqlWizardAppVersion {
    <#
    .SYNOPSIS
        Saves the signed-in user's draft as a new version of a definition.

    .DESCRIPTION
        Takes the user's draft of an install definition and saves it as the
        next version with Save-SqlWizardDefinitionVersion, which checks the
        whole definition again, keeps a copy of the chosen profiles' current
        settings with the version, and removes the draft. Refuses to save when
        nothing changed since the latest version, so no empty versions are
        created, and when the draft breaks a policy rule (plan P34). An invalid definition throws an ArgumentException whose
        Data['ValidationErrors'] holds the errors. Uses the signed-in PSU user
        and roles. Needs the Author permission on the definition's customer;
        a reader gets an UnauthorizedAccessException.

    .PARAMETER DefinitionId
        ID of the install definition whose draft is saved.

    .EXAMPLE
        Save-SqlWizardAppVersion -DefinitionId $DefinitionId -Confirm:$false

        Saves the draft as the next version and returns that version.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $DefinitionId
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $review = Get-SqlWizardReview -Context $context -DefinitionId $DefinitionId
    if ($review.Permission -ne 'Author') {
        throw [System.UnauthorizedAccessException]::new("Saving a version of '$($review.Definition.Name)' needs the Author permission.")
    }
    if (@($review.Violations).Count -gt 0) {
        throw [System.InvalidOperationException]::new("The draft of '$($review.Definition.Name)' breaks $(@($review.Violations).Count) policy rule(s); step 10 lists them. No version was saved.")
    }
    if (-not $review.HasChanges) {
        throw [System.InvalidOperationException]::new("Nothing changed since version $($review.LatestVersion); no new version was saved.")
    }

    $state = Get-SqlWizardDraftState -Context $context -DefinitionId $DefinitionId
    if (-not $PSCmdlet.ShouldProcess($state.Definition.Name, 'Save the draft as a new version')) {
        return
    }

    $saveParameters = @{
        Context      = $context
        DefinitionId = $DefinitionId
        Topology     = [string]$state.Topology
        SqlVersion   = [string]$state.SqlVersion
        Answers      = $state.Answers
        Node         = @($state.Nodes)
        ProfileId    = @($state.ProfileIds)
        CustomStep   = @($state.CustomSteps)
    }
    Save-SqlWizardDefinitionVersion @saveParameters
}
