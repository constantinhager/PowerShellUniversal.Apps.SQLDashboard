BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')

    function Get-TestDefinitionError {
        param (
            [hashtable]
            $Change = @{},

            [string[]]
            $Remove = @(),

            [object[]]
            $Node = @(New-SqlWizardTestNode -ComputerName 'SQL1'),

            [string]
            $Topology = 'Standalone',

            [string]
            $SqlVersion = '2022',

            [int[]]
            $Step
        )

        $answers = New-SqlWizardTestAnswers
        foreach ($key in $Change.Keys) {
            $answers[$key] = $Change[$key]
        }
        foreach ($key in $Remove) {
            $answers.Remove($key)
        }

        $parameters = @{
            Topology            = $Topology
            SqlVersion          = $SqlVersion
            Answers             = $answers
            Node                = $Node
            SupportedSqlVersion = @('2017', '2019', '2022', '2025')
        }
        if ($Step) {
            $parameters.Step = $Step
        }

        InModuleScope -ModuleName $script:moduleName -Parameters @{ Parameters = $parameters } -ScriptBlock {
            param ($Parameters)
            Test-SqlWizardDefinition @Parameters
        }
    }
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Test-SqlWizardDefinition' -Tag 'Unit' {
    It 'Accepts a complete standalone definition' {
        Get-TestDefinitionError | Should -BeNullOrEmpty
    }

    It 'Accepts virtual accounts, mixed mode with a secret reference, and every optional setting' {
        $change = @{
            engineAccount      = @{ type = 'Virtual' }
            agentAccount       = @{ type = 'DomainUser'; name = 'CONTOSO\svc-agent'; secretName = 'Dev.SqlAgent' }
            authenticationMode = 'Mixed'
            saSecretName       = 'Dev.SqlSa'
            updatePath         = '\\fileserver\media\SQL2022\CU'
            features           = @('Engine', 'FullText')
            tlsThumbprint      = ('AB' * 20)
            registerSpn        = $false
            maxMemoryMB        = 28672
            maxDop             = 4
            costThreshold      = 50
            tempDbFileCount    = 8
            tempDbFileSizeMB   = 1024
            errorLogCount      = 30
            optionalTools      = @('MaintenanceSolution', 'WhoIsActive')
        }

        Get-TestDefinitionError -Change $change | Should -BeNullOrEmpty
    }

    It 'Accepts Express without an agent account, but requires one for other editions' {
        Get-TestDefinitionError -Change @{ edition = 'Express' } -Remove 'agentAccount' | Should -BeNullOrEmpty
        (Get-TestDefinitionError -Remove 'agentAccount').Field | Should -Be 'agentAccount'
    }

    It 'Reports <Case> as an error of step <ExpectedStep> on <ExpectedField>' -ForEach @(
        @{ Case = 'an invalid node name'; Arguments = @{ Node = @(@{ ComputerName = 'SQL_01' }) }; ExpectedStep = 1; ExpectedField = 'nodes[1].ComputerName' }
        @{ Case = 'node memory given as text'; Arguments = @{ Node = @(@{ ComputerName = 'SQL1'; MemoryGB = '32' }) }; ExpectedStep = 1; ExpectedField = 'nodes[1].MemoryGB' }
        @{ Case = 'a version past extended support'; Arguments = @{ SqlVersion = '2016' }; ExpectedStep = 2; ExpectedField = 'sqlVersion' }
        @{ Case = 'an unknown edition'; Arguments = @{ Change = @{ edition = 'Web' } }; ExpectedStep = 2; ExpectedField = 'edition' }
        @{ Case = 'media on a local path'; Arguments = @{ Change = @{ mediaPath = 'D:\media' } }; ExpectedStep = 2; ExpectedField = 'mediaPath' }
        @{ Case = 'features without the engine'; Arguments = @{ Change = @{ features = @('FullText') } }; ExpectedStep = 3; ExpectedField = 'features' }
        @{ Case = 'an unknown feature'; Arguments = @{ Change = @{ features = @('Engine', 'PolyBase') } }; ExpectedStep = 3; ExpectedField = 'features' }
        @{ Case = 'an invalid instance name'; Arguments = @{ Change = @{ instanceName = 'Sales-1' } }; ExpectedStep = 3; ExpectedField = 'instanceName' }
        @{ Case = 'a gMSA without the dollar sign'; Arguments = @{ Change = @{ engineAccount = @{ type = 'Gmsa'; name = 'CONTOSO\sqldev01' } } }; ExpectedStep = 4; ExpectedField = 'engineAccount.name' }
        @{ Case = 'a domain user without a secret reference'; Arguments = @{ Change = @{ engineAccount = @{ type = 'DomainUser'; name = 'CONTOSO\svc-sql' } } }; ExpectedStep = 4; ExpectedField = 'engineAccount.secretName' }
        @{ Case = 'LocalSystem as account type'; Arguments = @{ Change = @{ agentAccount = @{ type = 'LocalSystem' } } }; ExpectedStep = 4; ExpectedField = 'agentAccount.type' }
        @{ Case = 'mixed mode without an sa secret reference'; Arguments = @{ Change = @{ authenticationMode = 'Mixed' } }; ExpectedStep = 4; ExpectedField = 'saSecretName' }
        @{ Case = 'no sysadmin group'; Arguments = @{ Change = @{ sysadminGroups = @() } }; ExpectedStep = 4; ExpectedField = 'sysadminGroups' }
        @{ Case = 'SSMS without a layout'; Arguments = @{ Change = @{ installSsms = $true } }; ExpectedStep = 8; ExpectedField = 'ssmsPath' }
        @{ Case = 'an SSMS layout on a local path'; Arguments = @{ Change = @{ installSsms = $true; ssmsPath = 'D:\SSMS' } }; ExpectedStep = 8; ExpectedField = 'ssmsPath' }
        @{ Case = 'installSsms given as text'; Arguments = @{ Change = @{ installSsms = 'yes'; ssmsPath = '\\fs\media\SSMS' } }; ExpectedStep = 8; ExpectedField = 'installSsms' }
        @{ Case = 'a path with a parent segment'; Arguments = @{ Change = @{ dataPath = 'S:\Data\..\Windows' } }; ExpectedStep = 5; ExpectedField = 'dataPath' }
        @{ Case = 'a path on a drive the node lacks'; Arguments = @{ Change = @{ logPath = 'L:\MSSQL\Log' } }; ExpectedStep = 5; ExpectedField = 'logPath' }
        @{ Case = 'a missing backup path'; Arguments = @{ Remove = @('backupPath') }; ExpectedStep = 5; ExpectedField = 'backupPath' }
        @{ Case = 'a port below 1024'; Arguments = @{ Change = @{ tcpPort = 80 } }; ExpectedStep = 6; ExpectedField = 'tcpPort' }
        @{ Case = 'a firewall flag given as text'; Arguments = @{ Change = @{ openFirewall = 'yes' } }; ExpectedStep = 6; ExpectedField = 'openFirewall' }
        @{ Case = 'max memory above the node memory'; Arguments = @{ Change = @{ maxMemoryMB = 40000 } }; ExpectedStep = 8; ExpectedField = 'maxMemoryMB' }
        @{ Case = 'a MAXDOP above 64'; Arguments = @{ Change = @{ maxDop = 65 } }; ExpectedStep = 8; ExpectedField = 'maxDop' }
        @{ Case = 'an unknown answer'; Arguments = @{ Change = @{ startupScript = 'Remove-Item C:\' } }; ExpectedStep = 10; ExpectedField = 'startupScript' }
    ) {
        $errors = @(Get-TestDefinitionError @Arguments)

        $errors | Should -HaveCount 1
        $errors[0].Step | Should -Be $ExpectedStep
        $errors[0].Field | Should -Be $ExpectedField
    }

    It 'Checks only the requested steps and skips unknown answers' {
        $errors = @(Get-TestDefinitionError -Change @{ tcpPort = 80; instanceName = 'Sales-1'; extra = 1 } -Step 3)

        $errors.Field | Should -Be @('instanceName')
    }

    It 'Refuses virtual accounts for an availability group' {
        $errors = @(Get-TestDefinitionError -Topology AG -Change @{ engineAccount = @{ type = 'Virtual' } })

        $errors.Field | Should -Be @('topology', 'engineAccount.type')
    }
}
