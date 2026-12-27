function Invoke-SqlWizardScheduledVerification {
    <#
    .SYNOPSIS
        Runs the direct check of all definitions; the PSU schedule calls it every 15 minutes.

    .DESCRIPTION
        Phase 2 plan P23, WP16 slice 3: the schedule SQL Install Wizard
        direct verification runs it as the PSU service account. It checks
        the open and attested requests of the built-in steps GmsaAccount
        and Spn of every definition whose profiles set the channel Direct,
        read-only with the ActiveDirectory module, and records the run.
        Definitions with Manual upload are left alone.

    .PARAMETER DatabasePath
        Path of the wizard database; defaults to the setting SqlInstallWizard.Database.Path.

    .EXAMPLE
        Invoke-SqlWizardScheduledVerification

        Checks every direct request and returns how many were checked and changed.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $DatabasePath = (Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path')
    )

    $context = New-SqlWizardDataContext -UserName 'PSU schedule' -Role 'Administrator' -DatabasePath $DatabasePath
    $run = Invoke-SqlWizardDirectVerification -Context $context -Trigger Schedule
    [pscustomobject]@{
        PSTypeName = 'SqlWizard.ScheduledVerification'
        Checked    = $run.Checked
        Changed    = $run.Changed
        Errors     = $run.Errors
    }
}
