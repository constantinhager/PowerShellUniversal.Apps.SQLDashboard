function Show-SqlWizardAppStepDetail {
    <#
    .SYNOPSIS
        Draws the details of a library step: manifest, parameters, and README.

    .DESCRIPTION
        Draws one step of Get-SqlWizardAppStepLibrary for the step library
        and customer steps pages: the description, the manifest facts in two
        columns (owner, phase and order, scope, topologies and modes as
        chips, restart, dependencies, hash), the typed parameters, and the
        README as formatted Markdown. The README comes from a third party:
        HTML outside code is escaped, images become their text, and links
        with a script scheme are dropped, so it cannot add markup or load
        anything. The function exists so that click handlers, which
        PowerShell Universal runs in another runspace, can reach it as a
        module command.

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

    $muted = @{ color = 'text.secondary' }
    $section = @{ mt = 3; mb = 1; fontWeight = 600 }

    New-UDTypography -Text $Step.Description -Variant 'body1' -Sx @{ mb = 2 }

    # Manifest facts: a label column and a value column.
    $facts = [ordered]@{
        'Owner'           = "$($Step.Owner), team $($Step.OwnerTeam)"
        'Phase and order' = "$($Step.Phase), order $($Step.Order)"
        'Scope'           = $Step.Scope
        'Topologies'      = [string[]]@($Step.Topologies)
        'Modes'           = [string[]]@($Step.ExecutionModes)
        'Restart'         = if ($Step.RequiresReboot) { 'The node restarts after the step' } else { 'No restart' }
        'Depends on'      = if (@($Step.DependsOn).Count -gt 0) { @($Step.DependsOn) -join ', ' } else { 'Nothing' }
    }
    New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'grid'; gridTemplateColumns = '150px 1fr'; columnGap = '16px'; rowGap = '8px'; alignItems = 'center' } } -Content {
        foreach ($fact in $facts.GetEnumerator()) {
            New-UDTypography -Text $fact.Key -Variant 'body2' -Sx $muted
            if ($fact.Value -is [array]) {
                New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; gap = '6px'; flexWrap = 'wrap' } } -Content {
                    foreach ($item in $fact.Value) {
                        New-UDChip -Label $item -Size 'small' -Variant 'outlined'
                    }
                }
            }
            else {
                New-UDTypography -Text $fact.Value -Variant 'body2'
            }
        }
        New-UDTypography -Text 'Hash' -Variant 'body2' -Sx $muted
        New-UDTypography -Text $Step.Hash -Variant 'body2' -Sx @{ fontFamily = 'Consolas, monospace'; fontSize = '12px'; wordBreak = 'break-all'; color = 'text.secondary' }
    }

    New-UDTypography -Text 'Parameters' -Variant 'subtitle1' -Sx $section
    $parameters = @($Step.Parameters | Where-Object -FilterScript { $_ })
    if ($parameters.Count -eq 0) {
        New-UDTypography -Text 'The step takes no parameters.' -Variant 'body2' -Sx $muted
    }
    foreach ($parameter in $parameters) {
        New-UDElement -Tag 'div' -Attributes @{ style = @{ border = '1px solid #e3e6eb'; borderRadius = '6px'; padding = '8px 12px'; marginBottom = '8px' } } -Content {
            New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; gap = '8px'; alignItems = 'center' } } -Content {
                New-UDTypography -Text $parameter['Name'] -Variant 'body2' -Sx @{ fontFamily = 'Consolas, monospace'; fontWeight = 600 }
                New-UDChip -Label $parameter['Type'] -Size 'small' -Variant 'outlined'
                New-UDChip -Label $(if ($parameter['Required']) { 'required' } else { 'optional' }) -Size 'small'
            }
            if ($parameter['Help']) {
                New-UDTypography -Text $parameter['Help'] -Variant 'body2' -Sx @{ color = 'text.secondary'; mt = 0.5 }
            }
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Readme)) {
        New-UDTypography -Text 'README' -Variant 'subtitle1' -Sx $section
        # Escape HTML outside code, keep image text only, and drop script links; code spans and fences stay as written.
        $parts = [regex]::Split($Readme, '(?s)(```.*?```|`[^`\r\n]*`)')
        $safe = foreach ($part in $parts) {
            if ($part.StartsWith('`')) {
                $part
            }
            else {
                $text = $part.Replace('<', '&lt;')
                $text = [regex]::Replace($text, '!\[([^\]]*)\]\([^)]*\)', '$1')
                [regex]::Replace($text, '(?i)\]\(\s*(javascript|vbscript|data):(?:[^()]|\([^()]*\))*\)', ']()')
            }
        }
        New-UDElement -Tag 'div' -Attributes @{ style = @{ border = '1px solid #e3e6eb'; borderRadius = '6px'; padding = '4px 16px'; background = '#fafbfc' } } -Content {
            New-UDMarkdown -Children ($safe -join '')
        }
    }
}
