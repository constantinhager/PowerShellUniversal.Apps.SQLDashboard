function Get-SqlWizardProfileSettingCatalog {
    <#
    .SYNOPSIS
        Describes every setting a profile can hold, for the profile editor.

    .DESCRIPTION
        Returns one entry per wizard answer, in wizard step order, with the
        label the editor shows, a one-line explanation, the kind of input,
        the fixed choices where the wizard offers a list, and the profile
        layer that offers it. The kinds are Text, Choice, ChoiceList
        (several of a fixed list), List (free entries, one per line),
        Boolean, Integer, and Account (type, name, and secret of a service
        account). A site offers what changes with the place: domain, media
        shares, service accounts, sysadmin groups, and the TLS certificate.
        An environment offers what changes with Dev, Test, or Prod: all
        other settings. The baseline offers every setting. The names are
        those of Get-SqlWizardAnswerName, so a profile holds nothing the
        wizard does not know.

    .PARAMETER Name
        Returns only the entry of this setting. Returns nothing for a name
        that is not a wizard answer.

    .PARAMETER Kind
        Returns only the settings the profile layer offers: Baseline,
        Environment, or Site.

    .EXAMPLE
        Get-SqlWizardProfileSettingCatalog -Kind Site

        Returns the seven settings a site profile offers.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [string]
        $Name,

        [Parameter()]
        [ValidateSet('Baseline', 'Environment', 'Site')]
        [string]
        $Kind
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
        @{ Step = 1; Name = 'domain'; Label = 'Domain'; Kind = 'Text'; Layer = 'Site'; Help = 'DNS domain of the nodes at this site, for example contoso.com.' }
        @{ Step = 2; Name = 'edition'; Label = 'Edition'; Kind = 'Choice'; Layer = 'Environment'; Choices = @('Express', 'Developer', 'Evaluation', 'Standard', 'Enterprise'); Help = 'The SQL Server edition new definitions start with.' }
        @{ Step = 2; Name = 'mediaPath'; Label = 'Setup media'; Kind = 'Text'; Layer = 'Site'; Help = 'UNC path of the extracted setup media, reachable from the nodes.' }
        @{ Step = 2; Name = 'updatePath'; Label = 'Cumulative update'; Kind = 'Text'; Layer = 'Site'; Help = 'UNC path of the folder with the cumulative update.' }
        @{ Step = 2; Name = 'productKeySecret'; Label = 'Product key secret'; Kind = 'Text'; Layer = 'Environment'; Help = 'Name of the secret on the run host that holds the product key.' }
        @{ Step = 3; Name = 'features'; Label = 'Features'; Kind = 'ChoiceList'; Layer = 'Environment'; Choices = @('Engine', 'Replication', 'FullText'); Help = 'Features to install; the Database Engine is always one of them.' }
        @{ Step = 3; Name = 'instanceName'; Label = 'Instance name'; Kind = 'Text'; Layer = 'Environment'; Help = 'MSSQLSERVER for the default instance, or the name of a named instance.' }
        @{ Step = 3; Name = 'collation'; Label = 'Collation'; Kind = 'Text'; Layer = 'Environment'; Help = 'Server collation, for example Latin1_General_CI_AS.' }
        @{ Step = 4; Name = 'engineAccount'; Label = 'Database Engine account'; Kind = 'Account'; Layer = 'Site'; Choices = $accountTypes; Help = 'Service account of the Database Engine in the domain of this site.' }
        @{ Step = 4; Name = 'agentAccount'; Label = 'SQL Server Agent account'; Kind = 'Account'; Layer = 'Site'; Choices = $accountTypes; Help = 'Service account of SQL Server Agent; the wizard uses the Database Engine account when none is set.' }
        @{ Step = 4; Name = 'authenticationMode'; Label = 'Authentication mode'; Kind = 'Choice'; Layer = 'Environment'; Choices = @('Windows', 'Mixed'); Help = 'Windows logins only, or Windows and SQL Server logins.' }
        @{ Step = 4; Name = 'saSecretName'; Label = 'sa password secret'; Kind = 'Text'; Layer = 'Environment'; Help = 'With mixed mode: name of the secret on the run host that holds the sa password.' }
        @{ Step = 4; Name = 'sysadminGroups'; Label = 'sysadmin groups'; Kind = 'List'; Layer = 'Site'; Help = 'Windows groups that become sysadmin, as DOMAIN\Group, one per line.' }
        @{ Step = 5; Name = 'dataPath'; Label = 'Data path'; Kind = 'Text'; Layer = 'Environment'; Help = 'Folder for user database files on every node, for example D:\MSSQL\Data.' }
        @{ Step = 5; Name = 'logPath'; Label = 'Log path'; Kind = 'Text'; Layer = 'Environment'; Help = 'Folder for transaction log files.' }
        @{ Step = 5; Name = 'tempDbPath'; Label = 'TempDB path'; Kind = 'Text'; Layer = 'Environment'; Help = 'Folder for TempDB files.' }
        @{ Step = 5; Name = 'backupPath'; Label = 'Backup path'; Kind = 'Text'; Layer = 'Environment'; Help = 'Default backup folder of the instance.' }
        @{ Step = 5; Name = 'checkAllocationUnit'; Label = 'Check 64 KB allocation units'; Kind = 'Boolean'; Layer = 'Environment'; Help = 'Stops the run when a data, log, or TempDB volume is not formatted with 64 KB.' }
        @{ Step = 6; Name = 'tcpPort'; Label = 'TCP port'; Kind = 'Integer'; Layer = 'Environment'; Help = 'Static port of the instance, 1024 to 65535.' }
        @{ Step = 6; Name = 'openFirewall'; Label = 'Firewall rule'; Kind = 'Boolean'; Layer = 'Environment'; Help = 'Creates a Windows firewall rule for the port.' }
        @{ Step = 6; Name = 'tlsThumbprint'; Label = 'TLS certificate thumbprint'; Kind = 'Text'; Layer = 'Site'; Help = 'Certificate for encrypted connections, when the site has one.' }
        @{ Step = 6; Name = 'registerSpn'; Label = 'Register SPNs'; Kind = 'Boolean'; Layer = 'Environment'; Help = 'Registers the SPNs where the deploy identity has the rights.' }
        @{ Step = 8; Name = 'maxMemoryMB'; Label = 'Max server memory (MB)'; Kind = 'Integer'; Layer = 'Environment'; Help = 'At least 512; empty everywhere: computed from the node memory.' }
        @{ Step = 8; Name = 'maxDop'; Label = 'Max degree of parallelism'; Kind = 'Integer'; Layer = 'Environment'; Help = '0 to 64; empty everywhere: computed from the cores.' }
        @{ Step = 8; Name = 'costThreshold'; Label = 'Cost threshold for parallelism'; Kind = 'Integer'; Layer = 'Environment'; Help = '0 to 32767.' }
        @{ Step = 8; Name = 'tempDbFileCount'; Label = 'TempDB data files'; Kind = 'Integer'; Layer = 'Environment'; Help = '1 to 64; empty everywhere: computed from the cores.' }
        @{ Step = 8; Name = 'tempDbFileSizeMB'; Label = 'TempDB file size (MB)'; Kind = 'Integer'; Layer = 'Environment'; Help = 'Size of each TempDB data file, 8 to 1048576.' }
        @{ Step = 8; Name = 'errorLogCount'; Label = 'Error log files'; Kind = 'Integer'; Layer = 'Environment'; Help = 'Number of error log files SQL Server keeps, 6 to 99.' }
        @{ Step = 8; Name = 'optionalTools'; Label = 'Optional tools'; Kind = 'ChoiceList'; Layer = 'Environment'; Choices = @('MaintenanceSolution', 'WhoIsActive', 'FirstResponderKit'); Help = 'Community tools installed after SQL Server.' }
        @{ Step = 8; Name = 'installSsms'; Label = 'Install SSMS'; Kind = 'Boolean'; Layer = 'Environment'; Help = 'Installs SQL Server Management Studio on the nodes.' }
    )

    foreach ($entry in $entries) {
        if ($Name -and $entry.Name -cne $Name) {
            continue
        }
        if ($Kind -and $Kind -ne 'Baseline' -and $entry.Layer -ne $Kind) {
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
            Layer      = [string]$entry.Layer
            Choices    = [string[]]@($entry.Choices | Where-Object -FilterScript { $null -ne $_ })
        }
    }
}