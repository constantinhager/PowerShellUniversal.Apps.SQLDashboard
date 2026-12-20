function Join-SqlWizardProfileAnswer {
    <#
    .SYNOPSIS
        Applies the settings of the chosen profiles to the answers of a definition.

    .DESCRIPTION
        What a chosen profile sets always wins over the definition (phase 2
        plan P33, decision 2026-12-20). This returns the answers with the
        settings of the chosen profiles applied, a later layer over an
        earlier one, as the wizard shows and validates them. Only wizard
        answers are applied; the profile setting mediaMode is not an answer.
        A Lock rule of the baseline (Layers.BaselinePolicies, plan P34)
        applies its value the same way, with the origin Baseline, before the
        chosen profiles.
        With -Detail it returns instead one record per profile setting:
        Name, Label, Step, Value, and Origin (for example Environment Prod),
        plus DefinitionValue and Overridden when the definition stores its
        own value for that setting, and SameValue when that own value only
        repeats the profile value.

    .PARAMETER Answers
        Answers the definition stores itself, as a hashtable.

    .PARAMETER Layers
        Baseline and chosen profiles, in the shape of Get-SqlWizardDefinitionLayer.

    .PARAMETER Detail
        Returns one record per setting the chosen profiles set instead of the answers.

    .EXAMPLE
        $shown = Join-SqlWizardProfileAnswer -Answers $state.Answers -Layers $state.Layers

        Returns the answers with tcpPort 5000 when the chosen profile Prod sets it.

    .OUTPUTS
        System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Hashtable], [System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Collections.IDictionary]
        $Answers,

        [Parameter(Mandatory)]
        [AllowNull()]
        [System.Object]
        $Layers,

        [Parameter()]
        [switch]
        $Detail
    )

    $profileSettings = [ordered]@{}
    # A lock of the baseline keeps its value against the definition, like a profile value; a chosen profile that sets the
    # setting still wins and breaks the lock, which the policy check reports (plan P34).
    foreach ($rule in @($Layers.BaselinePolicies | Where-Object -FilterScript { $null -ne $_ })) {
        if ([string]$rule['type'] -eq 'Lock' -and $null -ne $rule['value']) {
            $profileSettings[[string]$rule['setting']] = @{ Value = $rule['value']; Origin = 'Baseline' }
        }
    }
    foreach ($chosenProfile in @($Layers.Profiles | Where-Object -FilterScript { $null -ne $_ })) {
        $settings = if ($chosenProfile.Settings -is [System.Collections.IDictionary]) { $chosenProfile.Settings } else { @{} }
        foreach ($name in @($settings.Keys)) {
            $profileSettings[$name] = @{ Value = $settings[$name]; Origin = $chosenProfile.Origin }
        }
    }

    if ($Detail) {
        $catalog = @{}
        foreach ($entry in Get-SqlWizardProfileSettingCatalog) {
            $catalog[$entry.Name] = $entry
        }
        foreach ($name in $profileSettings.Keys) {
            [pscustomobject]@{
                PSTypeName      = 'SqlWizard.ProfileAnswer'
                Name            = $name
                Label           = if ($catalog[$name]) { $catalog[$name].Label } else { $name }
                Step            = if ($catalog[$name]) { [int]$catalog[$name].Step } else { 0 }
                Value           = $profileSettings[$name].Value
                Origin          = $profileSettings[$name].Origin
                Overridden      = $Answers.Contains($name)
                DefinitionValue = $Answers[$name]
                SameValue       = $Answers.Contains($name) -and (ConvertTo-SqlWizardCanonicalJson -Value $Answers[$name]) -ceq (ConvertTo-SqlWizardCanonicalJson -Value $profileSettings[$name].Value)
            }
        }
        return
    }

    $joined = @{}
    foreach ($name in @($Answers.Keys)) {
        $joined[$name] = $Answers[$name]
    }
    $answerNames = @(Get-SqlWizardAnswerName)
    foreach ($name in $profileSettings.Keys) {
        if ($name -cin $answerNames) {
            $joined[$name] = $profileSettings[$name].Value
        }
    }
    $joined
}
