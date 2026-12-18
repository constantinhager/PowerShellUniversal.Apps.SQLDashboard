function Get-SqlWizardProfileSettingCatalog {
    <#
    .SYNOPSIS
        Describes every setting a profile can hold, for the profiles page.

    .DESCRIPTION
        Returns one entry per wizard answer, in wizard step order, with the
        label the wizard shows for it, the kind of input the profiles page
        offers, and the allowed choices where the wizard offers a fixed
        list. The kinds are Text, Choice, ChoiceList (several of a fixed
        list), List (free entries, one per line), Boolean, Integer, and
        Account (type, name, and secret of a service account). The names
        are those of Get-SqlWizardAnswerName, so a profile holds nothing the
        wizard does not know.

    .PARAMETER Name
        Returns only the entry of this setting. Returns nothing for a name
        that is not a wizard answer.

    .EXAMPLE
        Get-SqlWizardProfileSettingCatalog -Name 'tcpPort'

        Returns the entry of the TCP port: step 6, kind Integer.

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

    # Each entry stays one array: the leading comma keeps @() from flattening it into the list.
    $entries = @(
        , @(1, 'domain', 'Domain', 'Text', $null)
        , @(2, 'edition', 'Edition', 'Choice', @('Express', 'Developer', 'Evaluation', 'Standard', 'Enterprise'))
        , @(2, 'mediaPath', 'Setup media', 'Text', $null)
        , @(2, 'updatePath', 'Cumulative update', 'Text', $null)
        , @(2, 'productKeySecret', 'Product key secret', 'Text', $null)
        , @(3, 'features', 'Features', 'ChoiceList', @('Engine', 'Replication', 'FullText'))
        , @(3, 'instanceName', 'Instance name', 'Text', $null)
        , @(3, 'collation', 'Collation', 'Text', $null)
        , @(4, 'engineAccount', 'Database Engine account', 'Account', @('Gmsa', 'DomainUser', 'Virtual'))
        , @(4, 'agentAccount', 'SQL Server Agent account', 'Account', @('Gmsa', 'DomainUser', 'Virtual'))
        , @(4, 'authenticationMode', 'Authentication mode', 'Choice', @('Windows', 'Mixed'))
        , @(4, 'saSecretName', 'sa password secret', 'Text', $null)
        , @(4, 'sysadminGroups', 'sysadmin groups', 'List', $null)
        , @(5, 'dataPath', 'Data path', 'Text', $null)
        , @(5, 'logPath', 'Log path', 'Text', $null)
        , @(5, 'tempDbPath', 'TempDB path', 'Text', $null)
        , @(5, 'backupPath', 'Backup path', 'Text', $null)
        , @(5, 'checkAllocationUnit', 'Check 64 KB allocation units', 'Boolean', $null)
        , @(6, 'tcpPort', 'TCP port', 'Integer', $null)
        , @(6, 'openFirewall', 'Create a firewall rule for the port', 'Boolean', $null)
        , @(6, 'tlsThumbprint', 'TLS certificate thumbprint', 'Text', $null)
        , @(6, 'registerSpn', 'Register the SPNs', 'Boolean', $null)
        , @(8, 'maxMemoryMB', 'Max server memory (MB)', 'Integer', $null)
        , @(8, 'maxDop', 'Max degree of parallelism', 'Integer', $null)
        , @(8, 'costThreshold', 'Cost threshold for parallelism', 'Integer', $null)
        , @(8, 'tempDbFileCount', 'TempDB data files', 'Integer', $null)
        , @(8, 'tempDbFileSizeMB', 'TempDB file size (MB)', 'Integer', $null)
        , @(8, 'errorLogCount', 'Error log files', 'Integer', $null)
        , @(8, 'optionalTools', 'Optional tools', 'ChoiceList', @('MaintenanceSolution', 'WhoIsActive', 'FirstResponderKit'))
        , @(8, 'installSsms', 'Install SQL Server Management Studio', 'Boolean', $null)
    )

    foreach ($entry in $entries) {
        if ($Name -and $entry[1] -cne $Name) {
            continue
        }
        [pscustomobject]@{
            PSTypeName = 'SqlWizard.ProfileSetting'
            Step       = [int]$entry[0]
            Name       = [string]$entry[1]
            Label      = [string]$entry[2]
            Kind       = [string]$entry[3]
            Choices    = [string[]]@($entry[4])
        }
    }
}