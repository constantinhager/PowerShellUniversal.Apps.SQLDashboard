function Get-SqlWizardAnswerName {
    <#
    .SYNOPSIS
        Returns the names of every answer an install definition may hold.

    .DESCRIPTION
        Returns the answer names of wizard steps 1 to 8 in the order of the
        plan's Definition answers table. Validation refuses any other answer,
        and the configuration merge refuses any other setting in a profile
        layer or a node override, so the list lives in one place.

    .EXAMPLE
        'maxDop' -cin (Get-SqlWizardAnswerName)

        Returns $true, because maxDop is a known answer.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param ()

    [string[]]$answerNames = @(
        'domain', 'edition', 'mediaPath', 'updatePath', 'productKeySecret', 'features', 'instanceName', 'collation',
        'engineAccount', 'agentAccount', 'authenticationMode', 'saSecretName', 'sysadminGroups',
        'dataPath', 'logPath', 'tempDbPath', 'backupPath', 'checkAllocationUnit', 'tcpPort', 'openFirewall', 'tlsThumbprint', 'registerSpn',
        'maxMemoryMB', 'maxDop', 'costThreshold', 'tempDbFileCount', 'tempDbFileSizeMB', 'errorLogCount', 'optionalTools', 'installSsms', 'ssmsPath'
    )
    foreach ($answerName in $answerNames) {
        $answerName
    }
}
