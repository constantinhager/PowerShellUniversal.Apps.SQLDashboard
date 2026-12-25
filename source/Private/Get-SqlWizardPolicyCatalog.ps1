function Get-SqlWizardPolicyCatalog {
    <#
    .SYNOPSIS
        Describes which policy rules each setting allows.

    .DESCRIPTION
        Returns one entry per setting a policy can name (phase 2 plan P34):
        every setting of the profile editor, plus memoryLeftMB, the memory a
        node keeps for Windows (its RAM minus max server memory), which is
        computed per node and only takes a minimum. Each entry has the name,
        label, wizard step, kind, the fixed choices (Forbidden picks from
        them), and Types, the rule types the setting allows: Lock for every
        setting a profile can set, Range for numbers, Required for anything
        that can be empty, and Forbidden for choices, choice lists, service
        account types, and free text.

    .PARAMETER Name
        Returns only the entry of this setting; nothing for an unknown name.

    .EXAMPLE
        Get-SqlWizardPolicyCatalog -Name 'maxDop'

        Returns the entry of MAXDOP with the types Lock, Range, and Required.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [string]
        $Name
    )

    $typesByKind = @{
        Text       = @('Lock', 'Required', 'Forbidden')
        Choice     = @('Lock', 'Required', 'Forbidden')
        ChoiceList = @('Lock', 'Required', 'Forbidden')
        Account    = @('Lock', 'Required', 'Forbidden')
        List       = @('Lock', 'Required')
        Boolean    = @('Lock')
        Integer    = @('Lock', 'Range', 'Required')
    }

    $entries = @(
        foreach ($setting in Get-SqlWizardProfileSettingCatalog) {
            $choices = if ($setting.Kind -eq 'Account') { [string[]]@('Gmsa', 'DomainUser', 'Virtual') } else { $setting.Choices }
            [pscustomobject]@{
                PSTypeName = 'SqlWizard.PolicySetting'
                Name       = $setting.Name
                Label      = $setting.Label
                Step       = $setting.Step
                Kind       = $setting.Kind
                Choices    = [string[]]@($choices)
                Types      = [string[]]$typesByKind[$setting.Kind]
                Computed   = $false
            }
        }
        [pscustomobject]@{
            PSTypeName = 'SqlWizard.PolicySetting'
            Name       = 'memoryLeftMB'
            Label      = 'Memory left for Windows (MB)'
            Step       = 8
            Kind       = 'Integer'
            Choices    = [string[]]@()
            Types      = [string[]]@('Range')
            Computed   = $true
        }
    )

    foreach ($entry in $entries) {
        if (-not $Name -or $entry.Name -ceq $Name) {
            $entry
        }
    }
}
