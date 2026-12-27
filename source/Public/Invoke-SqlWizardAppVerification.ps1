function Invoke-SqlWizardAppVerification {
    <#
    .SYNOPSIS
        Runs the direct check of an install definition's requests now for the signed-in user.

    .DESCRIPTION
        Re-run verification in step 10 (phase 2 WP16 slice 3, plan P23).
        The user comes from the app's $User and $Roles, never from a
        parameter, and needs read access to the definition. With the
        channel Direct, PSU asks AD now for the open and attested requests
        of the built-in steps and applies the outcomes; the requests of
        custom steps still need the run host's signed result. With Manual
        upload nothing is checked, and the page shows the command for the
        run host. Returns the channel and what was checked.

    .PARAMETER DefinitionId
        ID of the install definition whose requests are checked.

    .EXAMPLE
        Invoke-SqlWizardAppVerification -DefinitionId $definition.Id

        Returns Channel, Checked, Changed, Errors, and one result per request.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $DefinitionId
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $verification = Get-SqlWizardVerification -Context $context -DefinitionId $DefinitionId
    $run = if ($verification.Channel -ceq 'Direct') {
        Invoke-SqlWizardDirectVerification -Context $context -DefinitionId $DefinitionId -Trigger User
    }
    [pscustomobject]@{
        PSTypeName = 'SqlWizard.VerificationRerun'
        Channel    = $verification.Channel
        Checked    = if ($run) { $run.Checked } else { 0 }
        Changed    = if ($run) { $run.Changed } else { 0 }
        Errors     = if ($run) { $run.Errors } else { [string[]]@() }
        Results    = if ($run) { $run.Results } else { @() }
    }
}
