# Shared setup for the data access tests. Dot-source it in BeforeAll after
# importing the module.

function Initialize-SqlWizardTestDatabase {
    <#
        Creates a migrated database with the customers Contoso and Fabrikam and
        returns caller contexts: Admin (PSU Administrator), ContosoAuthor,
        ContosoReader, FabrikamAuthor, and NoCustomer (no customer role).
    #>
    param (
        [Parameter(Mandatory)]
        [string]
        $DatabasePath
    )

    InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ DatabasePath = $DatabasePath } -ScriptBlock {
        param ($DatabasePath)

        $null = Update-SqlWizardDatabase -DatabasePath $DatabasePath
        $admin = New-SqlWizardDataContext -UserName 'admin' -Role 'Administrator' -DatabasePath $DatabasePath
        $contoso = New-SqlWizardCustomer -Context $admin -Name 'Contoso'
        $fabrikam = New-SqlWizardCustomer -Context $admin -Name 'Fabrikam'

        $null = Add-SqlWizardCustomerRole -Context $admin -CustomerId $contoso.Id -RoleName 'Contoso-Author' -Permission Author -IdentityGroup 'LAB\Contoso-Authors'
        $null = Add-SqlWizardCustomerRole -Context $admin -CustomerId $contoso.Id -RoleName 'Contoso-Reader' -Permission Read -IdentityGroup 'LAB\Contoso-Readers'
        $null = Add-SqlWizardCustomerRole -Context $admin -CustomerId $fabrikam.Id -RoleName 'Fabrikam-Author' -Permission Author -IdentityGroup 'LAB\Fabrikam-Authors'

        [pscustomobject]@{
            DatabasePath   = $DatabasePath
            ContosoId      = $contoso.Id
            FabrikamId     = $fabrikam.Id
            Admin          = $admin
            ContosoAuthor  = New-SqlWizardDataContext -UserName 'alice' -Role 'SqlWizard-User', 'Contoso-Author' -DatabasePath $DatabasePath
            ContosoReader  = New-SqlWizardDataContext -UserName 'bob' -Role 'SqlWizard-User', 'Contoso-Reader' -DatabasePath $DatabasePath
            FabrikamAuthor = New-SqlWizardDataContext -UserName 'carol' -Role 'SqlWizard-User', 'Fabrikam-Author' -DatabasePath $DatabasePath
            NoCustomer     = New-SqlWizardDataContext -UserName 'dave' -Role 'SqlWizard-User' -DatabasePath $DatabasePath
        }
    }
}

function New-SqlWizardTestAnswers {
    <#
        Returns a complete, valid set of standalone answers with every path on
        drive S, matching the volumes of New-SqlWizardTestNode.
    #>
    @{
        domain             = 'contoso.com'
        edition            = 'Developer'
        mediaPath          = '\\fileserver\media\SQL2022'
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
        tcpPort            = 1433
        openFirewall       = $true
    }
}

function New-SqlWizardTestNode {
    <#
        Returns a valid node with 32 GB, 8 cores, and one 40 GB volume S.
    #>
    param (
        [Parameter(Mandatory)]
        [string]
        $ComputerName
    )

    @{ ComputerName = $ComputerName; MemoryGB = 32; LogicalCores = 8; Volumes = @(@{ Letter = 'S'; SizeGB = 40 }) }
}

function New-SqlWizardTestDefinitionVersion {
    <#
        Creates an install definition with one saved standalone version for the
        context's customer and returns the version.
    #>
    param (
        [Parameter(Mandatory)]
        [object]
        $Context,

        [Parameter(Mandatory)]
        [string]
        $CustomerId,

        [Parameter(Mandatory)]
        [string]
        $Name,

        [Parameter()]
        [hashtable]
        $AnswerOverride = @{}
    )

    $answers = New-SqlWizardTestAnswers
    foreach ($key in $AnswerOverride.Keys) {
        $answers[$key] = $AnswerOverride[$key]
    }
    $node = New-SqlWizardTestNode -ComputerName "$Name-N1"

    InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Context = $Context; CustomerId = $CustomerId; Name = $Name; Answers = $answers; Node = $node } -ScriptBlock {
        param ($Context, $CustomerId, $Name, $Answers, $Node)

        $definition = New-SqlWizardDefinition -Context $Context -CustomerId $CustomerId -Name $Name -Owner 'DBA team'
        $saveParameters = @{
            Context      = $Context
            DefinitionId = $definition.Id
            Topology     = 'Standalone'
            SqlVersion   = '2022'
            Answers      = $Answers
            Node         = @($Node)
        }
        Save-SqlWizardDefinitionVersion @saveParameters
    }
}

function Get-SqlWizardTestRowCount {
    <#
        Returns the number of rows of a table, read directly from the database.
    #>
    param (
        [Parameter(Mandatory)]
        [string]
        $DatabasePath,

        [Parameter(Mandatory)]
        [ValidateSet('Customer', 'CustomerRole', 'InstallDefinition', 'DefinitionDraft', 'DefinitionVersion', 'Node', 'Package', 'SqlVersion', 'BaselineProfile', 'SchemaVersion', 'SoftwareRequirement', 'ProfileLayer', 'Profile', 'DefinitionProfile')]
        [string]
        $Table
    )

    InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ DatabasePath = $DatabasePath; Table = $Table } -ScriptBlock {
        param ($DatabasePath, $Table)

        $connection = Open-SqlWizardConnection -DatabasePath $DatabasePath
        try {
            # The table name comes from the ValidateSet above, never from input.
            [int](Invoke-SqlWizardQuery -Connection $connection -As Scalar -CommandText "SELECT COUNT(*) FROM $Table;")
        }
        finally {
            $connection.Dispose()
        }
    }
}
