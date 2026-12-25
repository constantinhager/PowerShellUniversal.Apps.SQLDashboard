function Get-SqlWizardProfileSettingCatalog {
    <#
    .SYNOPSIS
        Describes every setting a profile can hold, for the profile editor.

    .DESCRIPTION
        Returns one entry per wizard answer, in wizard step order, with the
        label the editor shows, a one-line explanation, the kind of input,
        and the fixed choices where the wizard offers a list. The kinds are
        Text, Choice, ChoiceList (several of a fixed list), List (free
        entries, one per line), Boolean, Integer, and Account (type, name,
        and secret of a service account). Every profile, the baseline
        included, offers every setting (phase 2 plan P33). Besides the
        answers of Get-SqlWizardAnswerName the catalog holds mediaMode, how
        setup reads the media, so a profile holds nothing the wizard and the
        package do not know.

    .PARAMETER Name
        Returns only the entry of this setting. Returns nothing for a name
        that is not a known setting.

    .EXAMPLE
        Get-SqlWizardProfileSettingCatalog -Name 'tcpPort'

        Returns the entry of the TCP port setting.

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

    $stepTitles = @{
        1 = 'Domain'
        2 = 'Version and media'
        3 = 'Features and instance'
        4 = 'Accounts and authentication'
        5 = 'Paths'
        6 = 'Network'
        8 = 'Tuning and tools'
    }
    $accountTypes = @('Gmsa', 'DomainUser', 'Virtual')

    $entries = @(
        @{ Step = 1; Name = 'domain'; Label = 'Domain'; Kind = 'Text'; Help = 'DNS domain of the nodes at this site, for example contoso.com.' }
        @{ Step = 2; Name = 'edition'; Label = 'Edition'; Kind = 'Choice'; Choices = @('Express', 'Developer', 'Evaluation', 'Standard', 'Enterprise'); Help = 'The SQL Server edition new definitions start with.' }
        @{ Step = 2; Name = 'mediaPath'; Label = 'Setup media'; Kind = 'Text'; Help = 'UNC path of the extracted setup media, reachable from the nodes.' }
        @{ Step = 2; Name = 'updatePath'; Label = 'Cumulative update'; Kind = 'Text'; Help = 'UNC path of the folder with the cumulative update.' }
        @{ Step = 2; Name = 'mediaMode'; Label = 'Setup media access'; Kind = 'Choice'; Choices = @('Copy', 'CredSsp'); Help = 'Copy: the media is copied to each node first. CredSsp: setup reads the share directly, which needs CredSSP.' }
        @{ Step = 2; Name = 'productKeySecret'; Label = 'Product key secret'; Kind = 'Text'; Help = 'Name of the secret on the run host that holds the product key.' }
        @{ Step = 3; Name = 'features'; Label = 'Features'; Kind = 'ChoiceList'; Choices = @('Engine', 'Replication', 'FullText'); Help = 'Features to install; the Database Engine is always one of them.' }
        @{ Step = 3; Name = 'instanceName'; Label = 'Instance name'; Kind = 'Text'; Help = 'MSSQLSERVER for the default instance, or the name of a named instance.' }
        @{ Step = 3; Name = 'collation'; Label = 'Collation'; Kind = 'Text'; Help = 'Server collation from the list SQL Server offers, for example Latin1_General_CI_AS.' }
        @{ Step = 4; Name = 'engineAccount'; Label = 'Database Engine account'; Kind = 'Account'; Choices = $accountTypes; Help = 'Service account of the Database Engine in the domain of this site.' }
        @{ Step = 4; Name = 'agentAccount'; Label = 'SQL Server Agent account'; Kind = 'Account'; Choices = $accountTypes; Help = 'Service account of SQL Server Agent; the wizard uses the Database Engine account when none is set.' }
        @{ Step = 4; Name = 'gmsaOu'; Label = 'gMSA OU'; Kind = 'Text'; Help = 'OU in which the package creates a new gMSA, as a distinguished name; empty means the Managed Service Accounts container of the domain.' }
        @{ Step = 4; Name = 'authenticationMode'; Label = 'Authentication mode'; Kind = 'Choice'; Choices = @('Windows', 'Mixed'); Help = 'Windows logins only, or Windows and SQL Server logins.' }
        @{ Step = 4; Name = 'saSecretName'; Label = 'sa password secret'; Kind = 'Text'; Help = 'With mixed mode: name of the secret on the run host that holds the sa password.' }
        @{ Step = 4; Name = 'sysadminGroups'; Label = 'sysadmin groups'; Kind = 'List'; Help = 'Windows groups that become sysadmin, as DOMAIN\Group, one per line.' }
        @{ Step = 5; Name = 'dataPath'; Label = 'Data path'; Kind = 'Text'; Help = 'Folder for user database files on every node, for example D:\MSSQL\Data.' }
        @{ Step = 5; Name = 'logPath'; Label = 'Log path'; Kind = 'Text'; Help = 'Folder for transaction log files.' }
        @{ Step = 5; Name = 'tempDbPath'; Label = 'TempDB path'; Kind = 'Text'; Help = 'Folder for TempDB files.' }
        @{ Step = 5; Name = 'backupPath'; Label = 'Backup path'; Kind = 'Text'; Help = 'Default backup folder of the instance.' }
        @{ Step = 5; Name = 'checkAllocationUnit'; Label = 'Check 64 KB allocation units'; Kind = 'Boolean'; Help = 'Stops the run when a data, log, or TempDB volume is not formatted with 64 KB.' }
        @{ Step = 6; Name = 'tcpPort'; Label = 'TCP port'; Kind = 'Integer'; Help = 'Static port of the instance, 1024 to 65535.' }
        @{ Step = 6; Name = 'openFirewall'; Label = 'Firewall rule'; Kind = 'Boolean'; Help = 'Creates a Windows firewall rule for the port.' }
        @{ Step = 6; Name = 'tlsThumbprint'; Label = 'TLS certificate thumbprint'; Kind = 'Text'; Help = 'Certificate for encrypted connections, when the site has one.' }
        @{ Step = 6; Name = 'registerSpn'; Label = 'Register SPNs'; Kind = 'Boolean'; Help = 'Registers the SPNs where the deploy identity has the rights.' }
        @{ Step = 8; Name = 'maxMemoryMB'; Label = 'Max server memory (MB)'; Kind = 'Integer'; Help = 'At least 512; empty everywhere: computed from the node memory.' }
        @{ Step = 8; Name = 'maxDop'; Label = 'Max degree of parallelism'; Kind = 'Integer'; Help = '0 to 64; empty everywhere: computed from the cores.' }
        @{ Step = 8; Name = 'costThreshold'; Label = 'Cost threshold for parallelism'; Kind = 'Integer'; Help = '0 to 32767.' }
        @{ Step = 8; Name = 'tempDbFileCount'; Label = 'TempDB data files'; Kind = 'Integer'; Help = '1 to 64; empty everywhere: computed from the cores.' }
        @{ Step = 8; Name = 'tempDbFileSizeMB'; Label = 'TempDB file size (MB)'; Kind = 'Integer'; Help = 'Size of each TempDB data file, 8 to 1048576.' }
        @{ Step = 8; Name = 'errorLogCount'; Label = 'Error log files'; Kind = 'Integer'; Help = 'Number of error log files SQL Server keeps, 6 to 99.' }
        @{ Step = 8; Name = 'optionalTools'; Label = 'Optional tools'; Kind = 'ChoiceList'; Choices = @('MaintenanceSolution', 'WhoIsActive', 'FirstResponderKit'); Help = 'Community tools installed after SQL Server.' }
        @{ Step = 8; Name = 'installSsms'; Label = 'Install SSMS'; Kind = 'Boolean'; Help = 'Installs SQL Server Management Studio on the nodes.' }
    )

    foreach ($entry in $entries) {
        if ($Name -and $entry.Name -cne $Name) {
            continue
        }

        [pscustomobject]@{
            PSTypeName = 'SqlWizard.ProfileSetting'
            Step       = [int]$entry.Step
            StepTitle  = $stepTitles[[int]$entry.Step]
            Name       = [string]$entry.Name
            Label      = [string]$entry.Label
            Help       = [string]$entry.Help
            Kind       = [string]$entry.Kind
            Choices    = [string[]]@($entry.Choices | Where-Object -FilterScript { $null -ne $_ })
        }
    }
}