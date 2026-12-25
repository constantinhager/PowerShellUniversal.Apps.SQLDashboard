function Test-SqlWizardProfileSetting {
    <#
    .SYNOPSIS
        Validates the settings of a baseline, environment, or site profile.

    .DESCRIPTION
        A profile holds a subset of the wizard answers. Each setting must be
        a known answer name of Get-SqlWizardAnswerName, retired names
        included as unknown, and its value must pass the same checks as the
        wizard answer of that name. The function runs the definition
        validation of Test-SqlWizardDefinition over the settings and keeps
        only the problems of fields the profile sets, so a profile is never
        refused for an answer it leaves to the definition. Returns one
        validation error per problem, or nothing when the settings are
        valid (phase 2 plan P16). Besides the answers a profile may set
        mediaMode, how setup reads the media: Copy or CredSsp (plan P33).

    .PARAMETER Settings
        Profile settings as a dictionary of answer names and values, for
        example @{ authenticationMode = 'Windows'; maxDop = 4 }.

    .EXAMPLE
        Test-SqlWizardProfileSetting -Settings @{ tcpPort = 1433; edition = 'Enterprise' }

        Returns nothing, because both settings are valid wizard answers.

    .EXAMPLE
        Test-SqlWizardProfileSetting -Settings @{ maxDop = 'eight' }

        Returns an error for maxDop, because it must be a whole number.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Collections.IDictionary]
        $Settings
    )

    $knownAnswers = @(Get-SqlWizardAnswerName)
    $settingNames = @($Settings.Keys | ForEach-Object -Process { [string]$_ })

    foreach ($settingName in $settingNames) {
        if ($settingName -ceq 'mediaMode') {
            if ([string]$Settings[$settingName] -cnotin 'Copy', 'CredSsp') {
                [pscustomobject]@{
                    PSTypeName = 'SqlWizard.ValidationError'
                    Step       = 2
                    Field      = $settingName
                    Message    = 'Setup media access is Copy or CredSsp.'
                }
            }
        }
        elseif ($settingName -cnotin $knownAnswers) {
            [pscustomobject]@{
                PSTypeName = 'SqlWizard.ValidationError'
                Step       = 0
                Field      = $settingName
                Message    = "A profile cannot set '$settingName': it is not an answer of the wizard."
            }
        }
    }

    $answers = @{}
    foreach ($settingName in $settingNames) {
        if ($settingName -cin $knownAnswers) {
            $answers[$settingName] = $Settings[$settingName]
        }
    }
    if ($answers.Count -eq 0) {
        return
    }

    $definitionErrors = Test-SqlWizardDefinition -Topology 'Standalone' -SqlVersion '' -Answers $answers -Node @() -SupportedSqlVersion @()
    foreach ($definitionError in $definitionErrors) {
        # Field names of lists carry an index, for example sysadminGroups[1].
        $fieldName = ($definitionError.Field -split '[\[.]')[0]
        if ($fieldName -cin $answers.Keys) {
            $definitionError
        }
    }
}
