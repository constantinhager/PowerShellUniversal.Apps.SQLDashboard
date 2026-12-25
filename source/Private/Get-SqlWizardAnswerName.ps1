function Get-SqlWizardAnswerName {
    <#
    .SYNOPSIS
        Returns the names of every answer an install definition may hold.

    .DESCRIPTION
        Returns the answer names of wizard steps 1 to 8 in the order of the
        plan's Definition answers table. Validation refuses any other answer,
        and the configuration merge refuses any other setting in a profile
        layer or a node override, so the list lives in one place.

        With -Retired it returns the answers an earlier app version wrote
        and no step offers any more. A saved definition version may still
        hold one: the merge and the validation skip it, and saving a draft
        drops it.

    .PARAMETER Retired
        Returns the retired answer names instead.

    .EXAMPLE
        'maxDop' -cin (Get-SqlWizardAnswerName)

        Returns $true, because maxDop is a known answer.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter()]
        [switch]
        $Retired
    )

    if ($Retired) {
        # ssmsPath: step 8 asked for the SSMS layout until the customer's layout share replaced it (WP9, 2026-12-18).
        foreach ($retiredName in 'toolsPath', 'ssmsPath') {
            $retiredName
        }
        return
    }
    [string[]]$answerNames = @(
        'domain', 'edition', 'mediaPath', 'updatePath', 'productKeySecret', 'features', 'instanceName', 'collation',
        'engineAccount', 'agentAccount', 'gmsaOu', 'authenticationMode', 'saSecretName', 'sysadminGroups',
        'dataPath', 'logPath', 'tempDbPath', 'backupPath', 'checkAllocationUnit', 'tcpPort', 'openFirewall', 'tlsThumbprint', 'registerSpn',
        'maxMemoryMB', 'maxDop', 'costThreshold', 'tempDbFileCount', 'tempDbFileSizeMB', 'errorLogCount', 'optionalTools', 'installSsms'
    )
    foreach ($answerName in $answerNames) {
        $answerName
    }
}
