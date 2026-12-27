# Shared setup for the package template tests. Dot-source it in BeforeAll
# after importing PowerShellUniversal.Apps.SQLDashboard and dot-sourcing
# ..\SqlWizardTestHelper.ps1.

$script:templatePath = [System.IO.Path]::GetFullPath((Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\source\PackageTemplate'))

function Import-SqlInstallTestStub {
    <#
        Imports stand-ins for the dbatools and SecretManagement commands the
        steps call, so tests can mock them without those modules. Each stub
        throws when a test forgets to mock it.
    #>
    $stubs = [ordered]@{
        'Get-Secret'                   = 'Name, Vault, [switch]$AsPlainText'
        'Connect-DbaInstance'          = 'SqlInstance, [switch]$TrustServerCertificate'
        'Test-DbaPowerPlan'            = 'ComputerName, [pscredential]$Credential, [switch]$EnableException'
        'Test-DbaDiskAllocation'       = 'ComputerName, [switch]$NoSqlCheck, [pscredential]$Credential, [switch]$EnableException'
        'Set-DbaPowerPlan'             = 'ComputerName, [pscredential]$Credential, [switch]$EnableException'
        'Get-DbaFirewallRule'          = 'SqlInstance, Type, [pscredential]$Credential, [switch]$EnableException'
        'New-DbaFirewallRule'          = 'SqlInstance, Type, [pscredential]$Credential, [switch]$EnableException'
        'Set-DbaTcpPort'               = 'SqlInstance, Port, [pscredential]$Credential, [switch]$EnableException'
        'Get-DbaNetworkCertificate'    = 'SqlInstance, [pscredential]$Credential, [switch]$EnableException'
        'Set-DbaNetworkCertificate'    = 'SqlInstance, Thumbprint, [pscredential]$Credential, [switch]$EnableException'
        'Test-DbaSpn'                  = 'ComputerName, [pscredential]$Credential, [switch]$EnableException'
        'Set-DbaSpn'                   = 'SPN, ServiceAccount, [pscredential]$Credential, [switch]$EnableException'
        'Test-DbaMaxMemory'            = 'SqlInstance, [switch]$EnableException'
        'Test-DbaMaxDop'               = 'SqlInstance, [switch]$EnableException'
        'Get-DbaSpConfigure'           = 'SqlInstance, Name, [switch]$EnableException'
        'Set-DbaMaxMemory'             = 'SqlInstance, Max, [switch]$EnableException'
        'Set-DbaMaxDop'                = 'SqlInstance, MaxDop, [switch]$EnableException'
        'Set-DbaSpConfigure'           = 'SqlInstance, Name, Value, [switch]$EnableException'
        'Get-DbaErrorLogConfig'        = 'SqlInstance, [switch]$EnableException'
        'Set-DbaErrorLogConfig'        = 'SqlInstance, LogCount, [switch]$EnableException'
        'Restart-DbaService'           = 'SqlInstance, Type, [pscredential]$Credential, [switch]$Force, [switch]$EnableException'
        'Invoke-DbaQuery'              = 'SqlInstance, Database, Query, SqlParameter, As, [switch]$EnableException'
        'Install-DbaMaintenanceSolution' = 'SqlInstance, Database, LocalFile, [switch]$EnableException'
        'Install-DbaWhoIsActive'       = 'SqlInstance, Database, LocalFile, [switch]$EnableException'
        'Install-DbaFirstResponderKit' = 'SqlInstance, Database, LocalFile, [switch]$EnableException'
        'Get-DbatoolsConfigValue'      = 'FullName'
        'Get-ADServiceAccount'         = 'Identity, Properties, Server, [pscredential]$Credential'
        'New-ADServiceAccount'         = 'Name, SamAccountName, DNSHostName, Path, PrincipalsAllowedToRetrieveManagedPassword, Enabled, Server, [pscredential]$Credential'
        'Set-ADServiceAccount'         = 'Identity, PrincipalsAllowedToRetrieveManagedPassword, Server, [pscredential]$Credential'
    }

    $code = foreach ($name in $stubs.Keys) {
        $parameters = ($stubs[$name] -split ',\s*' | ForEach-Object -Process { if ($_ -match '^\[') { $_ } else { "`$$_" } }) -join ', '
        "function $name { [CmdletBinding(SupportsShouldProcess)] param ($parameters) throw '$name is not mocked.' }"
    }
    Get-Module -Name 'SqlInstallTestStub' | Remove-Module -Force
    New-Module -Name 'SqlInstallTestStub' -ScriptBlock ([scriptblock]::Create($code -join "`n")) | Import-Module -Global
}

function New-SqlInstallTestPackage {
    <#
        Generates a package from the real template with the module's
        generator and returns the folder it was extracted to.
    #>
    param (
        [Parameter(Mandatory)]
        [string]
        $Path,

        [Parameter()]
        [hashtable]
        $AnswerOverride = @{},

        [Parameter()]
        [hashtable[]]
        $Node
    )

    $data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $Path -ChildPath 'wizard.db')
    $answers = New-SqlWizardTestAnswers
    foreach ($key in $AnswerOverride.Keys) {
        $answers[$key] = $AnswerOverride[$key]
    }
    if (-not $Node) {
        $Node = @(New-SqlWizardTestNode -ComputerName 'SQLN1')
    }

    $parameters = @{ Context = $data.ContosoAuthor; CustomerId = $data.ContosoId; Answers = $answers; Node = $Node; OutputPath = (Join-Path -Path $Path -ChildPath 'out'); TemplatePath = $script:templatePath }
    $package = InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters $parameters -ScriptBlock {
        param ($Context, $CustomerId, $Answers, $Node, $OutputPath, $TemplatePath)
        $definition = New-SqlWizardDefinition -Context $Context -CustomerId $CustomerId -Name 'Orchestrated' -Owner 'DBA team'
        $version = Save-SqlWizardDefinitionVersion -Context $Context -DefinitionId $definition.Id -Topology 'Standalone' -SqlVersion '2022' -Answers $Answers -Node $Node
        New-SqlWizardPackage -Context $Context -DefinitionVersionId $version.Id -OutputPath $OutputPath -TemplatePath $TemplatePath
    }

    $packagePath = Join-Path -Path $Path -ChildPath 'package'
    Expand-Archive -LiteralPath $package.FilePath -DestinationPath $packagePath
    $packagePath
}

function New-SqlInstallTestContext {
    <#
        Returns a run context like Initialize-SqlInstallContext with valid
        standalone settings; Settings and Origin entries can be overridden.
    #>
    param (
        [Parameter()]
        [hashtable]
        $Settings = @{},

        [Parameter()]
        [hashtable]
        $Origin = @{},

        [Parameter()]
        [object]
        $Secrets = [pscustomobject]@{ Engine = $null; Agent = $null; Sa = $null; ProductKey = $null }
    )

    $effective = @{
        domain             = 'contoso.com'
        edition            = 'Developer'
        mediaPath          = '\\fileserver\media\SQL2022'
        mediaMode          = 'Copy'
        features           = @('Engine')
        instanceName       = 'MSSQLSERVER'
        collation          = 'Latin1_General_CI_AS'
        engineAccount      = @{ type = 'Gmsa'; name = 'CONTOSO\sqldev01$' }
        agentAccount       = @{ type = 'Gmsa'; name = 'CONTOSO\sqldev01$' }
        authenticationMode = 'Windows'
        sysadminGroups     = @('CONTOSO\SQL-Admins')
        dataPath           = 'S:\MSSQL\Data'
        logPath            = 'S:\MSSQL\Log'
        tempDbPath         = 'S:\MSSQL\TempDB'
        backupPath         = 'S:\MSSQL\Backup'
        tcpPort            = 14330
        openFirewall       = $true
        maxMemoryMB        = 28672
        maxDop             = 8
        tempDbFileCount    = 8
    }
    foreach ($key in $Settings.Keys) {
        $effective[$key] = $Settings[$key]
    }
    $originMap = @{ maxMemoryMB = 'Computed'; maxDop = 'Computed'; tempDbFileCount = 'Computed' }
    foreach ($key in $Origin.Keys) {
        $originMap[$key] = $Origin[$key]
    }

    [pscustomobject]@{
        ComputerName  = 'SQLN1'
        FirstNode     = 'SQLN1'
        NodeNames     = [string[]]@('SQLN1')
        Settings      = $effective
        Origin        = $originMap
        Facts         = @{ MemoryGB = 32; LogicalCores = 8 }
        SqlVersion    = '2022'
        Topology      = 'Standalone'
        SqlInstance   = if ($effective.instanceName -eq 'MSSQLSERVER') { 'SQLN1' } else { "SQLN1\$($effective.instanceName)" }
        SqlConnection = "SQLN1,$($effective.tcpPort)"
        NodeMediaRoot = 'C:\SqlInstallWizard\Media'
        PackageRoot   = 'TestDrive:\no-package'
        Session       = 'session'
        Credential    = $null
        Secrets       = $Secrets
        State         = @{ RestartSqlService = $false; CompletedSteps = [System.Collections.Generic.List[string]]::new() }
        Cache         = @{}
    }
}
