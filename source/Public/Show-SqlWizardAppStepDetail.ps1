function Show-SqlWizardAppStepDetail {
    <#
    .SYNOPSIS
        Draws the details of a library step: manifest, parameters, and README.

    .DESCRIPTION
        Draws one step of Get-SqlWizardAppStepLibrary for the step library
        and customer steps pages: description, owner, phase and order,
        scope, topologies, execution modes, reboot, dependencies, the typed
        parameters, the hash, and the README as plain text. The README comes
        from a third party, so it is shown as text and never as HTML. The
        function exists so that click handlers, which PowerShell Universal
        runs in another runspace, can reach it as a module command.

    .PARAMETER Step
        One step of Get-SqlWizardAppStepLibrary.

    .PARAMETER Readme
        Text of the step's README from Get-SqlWizardAppStepReadme.

    .EXAMPLE
        Show-SqlWizardAppStepDetail -Step $step -Readme (Get-SqlWizardAppStepReadme -StepVersionId $step.Id)

        Draws the step's details.

    .OUTPUTS
        System.Object
    #>
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Step,

        [Parameter()]
        [AllowEmptyString()]
        [string]
        $Readme = ''
    )

    New-UDTypography -Text $Step.Description -Variant 'body1' -GutterBottom
    $facts = [ordered]@{
        'Owner'           = "$($Step.Owner), team $($Step.OwnerTeam)"
        'Phase and order' = "$($Step.Phase) $($Step.Order)"
        'Scope'           = $Step.Scope
        'Topologies'      = @($Step.Topologies) -join ', '
        'Modes'           = @($Step.ExecutionModes) -join ', '
        'Restart'         = if ($Step.RequiresReboot) { 'The node restarts after the step' } else { 'No restart' }
        'Depends on'      = if (@($Step.DependsOn).Count -gt 0) { @($Step.DependsOn) -join ', ' } else { 'nothing' }
        'Hash'            = $Step.Hash
    }
    foreach ($fact in $facts.GetEnumerator()) {
        New-UDTypography -Text "$($fact.Key): $($fact.Value)" -Variant 'body2'
    }
    New-UDTypography -Text 'Parameters' -Variant 'subtitle2' -Sx @{ mt = 2 }
    $parameters = @($Step.Parameters | Where-Object -FilterScript { $_ })
    if ($parameters.Count -eq 0) {
        New-UDTypography -Text 'None' -Variant 'body2' -Sx @{ color = 'text.secondary' }
    }
    foreach ($parameter in $parameters) {
        $required = if ($parameter['Required']) { 'required' } else { 'optional' }
        $help = if ($parameter['Help']) { ": $($parameter['Help'])" } else { '' }
        New-UDTypography -Text "$($parameter['Name']) ($($parameter['Type']), $required)$help" -Variant 'body2'
    }
    if (-not [string]::IsNullOrWhiteSpace($Readme)) {
        New-UDTypography -Text 'README' -Variant 'subtitle2' -Sx @{ mt = 2 }
        New-UDElement -Tag 'pre' -Attributes @{ style = @{ whiteSpace = 'pre-wrap'; fontFamily = 'Consolas, monospace'; fontSize = '12px'; background = '#f5f7fb'; padding = '10px'; borderRadius = '4px' } } -Content { $Readme }
    }
}
