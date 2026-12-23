function Show-SqlWizardAppStepImportResult {
    <#
    .SYNOPSIS
        Draws the result of a step module import in the step library dialog.

    .DESCRIPTION
        Draws what Import-SqlWizardAppStepModule returned (mockup 3, chosen
        2026-12-23): for a refused version a summary and every reason grouped
        by the module and by step, with the warnings that do not block next
        to them; for an imported version its steps with phase, order, scope,
        and owner team, and the warnings. The text of the files is never
        shown, so a secret the scan found stays hidden. The function exists
        so that click handlers, which PowerShell Universal runs in another
        runspace, can reach it as a module command.

    .PARAMETER Result
        The object Import-SqlWizardAppStepModule returned.

    .EXAMPLE
        Show-SqlWizardAppStepImportResult -Result $result

        Draws the reasons of a refused import or the steps of an imported one.

    .OUTPUTS
        System.Object
    #>
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Result
    )

    $check = $Result.Check
    if ($Result.Status -eq 'Refused') {
        $count = @($Result.Reasons).Count
        New-UDTypography -Text "$count problem$(if ($count -ne 1) { 's' }). Nothing was copied to the step cache. Fix them in the module, publish a new version, and import that." -Variant 'body2' -Sx @{ color = 'text.secondary'; mb = 1 }
        if (-not $check) {
            foreach ($reason in @($Result.Reasons)) {
                New-UDAlert -Severity 'error' -Text $reason -Dense
            }
            return
        }
        if (@($check.Errors).Count -gt 0) {
            New-UDTypography -Text 'Module' -Variant 'subtitle2' -Sx @{ mt = 1 }
            foreach ($reason in @($check.Errors)) {
                New-UDAlert -Severity 'error' -Text $reason -Dense
            }
        }
        # The manifest name or version can differ from the one asked for; those reasons are not in the check.
        $checkReasons = @($check.Errors) + @($check.Steps | ForEach-Object -Process { $step = $_; $step.Errors | ForEach-Object -Process { "$($step.Name): $_" } })
        $otherReasons = @($Result.Reasons | Where-Object -FilterScript { $_ -notin $checkReasons })
        foreach ($reason in $otherReasons) {
            New-UDAlert -Severity 'error' -Text $reason -Dense
        }
    }
    else {
        $stepCount = @($check.Steps).Count
        New-UDTypography -Text "$stepCount step$(if ($stepCount -ne 1) { 's' }), enabled for no customer yet. Older versions of $($Result.ModuleName) are now Deprecated; customers that use them keep them." -Variant 'body2' -Sx @{ color = 'text.secondary'; mb = 1 }
    }
    foreach ($warning in @($check.Warnings)) {
        New-UDAlert -Severity 'warning' -Text "Warning (does not block): $warning" -Dense
    }
    foreach ($step in @($check.Steps)) {
        New-UDTypography -Text "Step $($step.Name)" -Variant 'subtitle2' -Sx @{ mt = 1 }
        foreach ($reason in @($step.Errors)) {
            New-UDAlert -Severity 'error' -Text $reason -Dense
        }
        foreach ($warning in @($step.Warnings)) {
            New-UDAlert -Severity 'warning' -Text "Warning (does not block): $warning" -Dense
        }
        if (@($step.Errors).Count -eq 0) {
            $manifest = $step.Manifest
            $summary = if ($manifest) { "$($manifest['Version']), $($manifest['Phase']) $($manifest['Order']), $($manifest['Scope']), owner team $($manifest['OwnerTeam'])" } else { '' }
            New-UDAlert -Severity 'success' -Text $(if ($Result.Status -eq 'Refused') { 'No problems.' } else { $summary }) -Dense
        }
    }
}
