@{
    ComputerName = 'SQLPAY01'
    Facts = @{
        LogicalCores = 16
        MemoryGB = 64
        Volumes = @(
            @{
                Letter = 'D'
                SizeGB = 500
            }
            @{
                Letter = 'L'
                SizeGB = 100
            }
            @{
                Letter = 'T'
                SizeGB = 50
            }
        )
    }
    NodeOrder = 1
    Origin = @{
        agentAccount = 'Definition'
        authenticationMode = 'Definition'
        backupPath = 'Definition'
        collation = 'Definition'
        costThreshold = 'Definition'
        dataPath = 'Definition'
        domain = 'Definition'
        edition = 'Definition'
        engineAccount = 'Definition'
        features = 'Definition'
        instanceName = 'Definition'
        logPath = 'Definition'
        maxDop = 'Computed'
        maxMemoryMB = 'Computed'
        mediaMode = 'Default'
        mediaPath = 'Definition'
        openFirewall = 'Definition'
        saSecretName = 'Definition'
        sysadminGroups = 'Definition'
        tcpPort = 'Definition'
        tempDbFileCount = 'Computed'
        tempDbPath = 'Definition'
    }
    Settings = @{
        agentAccount = @{
            name = 'CONTOSO\svc-sqlagent'
            secretName = 'SqlAgentPassword'
            type = 'DomainUser'
        }
        authenticationMode = 'Mixed'
        backupPath = 'D:\MSSQL\Backup'
        collation = 'Latin1_General_CI_AS'
        costThreshold = 50
        dataPath = 'D:\MSSQL\Data'
        domain = 'contoso.com'
        edition = 'Standard'
        engineAccount = @{
            name = 'CONTOSO\sqlpay01$'
            type = 'Gmsa'
        }
        features = @(
            'Engine'
            'FullText'
        )
        instanceName = 'PAYROLL'
        logPath = 'L:\MSSQL\Log'
        maxDop = 8
        maxMemoryMB = 54272
        mediaMode = 'Copy'
        mediaPath = '\\fileserver\media\SQL2022'
        openFirewall = $true
        saSecretName = 'SqlSaPassword'
        sysadminGroups = @(
            'CONTOSO\SQL-Admins'
            'CONTOSO\Payroll-DBA'
        )
        tcpPort = 14330
        tempDbFileCount = 8
        tempDbPath = 'T:\MSSQL\TempDB'
    }
}
