function Get-SqlWizardAppProfileEditorInput {
    <#
    .SYNOPSIS
        Reads the fields of the profile editor from the page.

    .DESCRIPTION
        Returns a hashtable with one entry per setting the profile layer
        offers, holding what the field shows, for
        Set-SqlWizardAppProfileSetting -Values. The fields have the IDs
        that Show-SqlWizardAppProfileEditor gives them: profileSetting-
        and the setting name, and for an account three fields that end in
        -type, -name, and -secretName. A choice or an account type left at
        Inherit becomes $null, which removes the setting from the profile;
        yes-or-no choices and lists stay as the page shows them and are
        converted when they are saved.

    .PARAMETER Kind
        The layer of the profile the editor shows: Baseline, Environment,
        or Site. It decides which fields are read.

    .EXAMPLE
        $values = Get-SqlWizardAppProfileEditorInput -Kind Site

        Reads the seven fields of a site profile from the page.

    .OUTPUTS
        System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Hashtable])]
    param (
        [Parameter(Mandatory)]
        [ValidateSet('Baseline', 'Environment', 'Site')]
        [string]
        $Kind
    )

    $read = {
        param ($Id)
        $element = Get-UDElement -Id $Id
        if ($element -is [System.Collections.IDictionary]) { $element['value'] } elseif ($element) { $element.value }
    }

    $values = @{}
    foreach ($setting in Get-SqlWizardProfileSettingCatalog -Kind $Kind) {
        $fieldId = "profileSetting-$($setting.Name)"
        switch ($setting.Kind) {
            'Account' {
                $accountType = [string](& $read "$fieldId-type")
                $values[$setting.Name] = if ($accountType -in '', 'inherit') {
                    $null
                }
                else {
                    @{
                        type       = $accountType
                        name       = [string](& $read "$fieldId-name")
                        secretName = [string](& $read "$fieldId-secretName")
                    }
                }
            }
            'Choice' {
                $choice = [string](& $read $fieldId)
                $values[$setting.Name] = if ($choice -in '', 'inherit') { $null } else { $choice }
            }
            'ChoiceList' {
                $values[$setting.Name] = @(& $read $fieldId | Where-Object -FilterScript { -not [string]::IsNullOrWhiteSpace([string]$_) })
            }
            default {
                $values[$setting.Name] = & $read $fieldId
            }
        }
    }
    $values
}