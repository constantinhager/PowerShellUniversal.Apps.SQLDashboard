BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'SqlInstallTestHelper.ps1')
    Import-SqlInstallTestStub

    # The steps load with the engine module straight from the template; no package is needed.
    Get-Module -Name 'SqlInstall' | Remove-Module -Force
    Import-Module -Name (Join-Path -Path $script:templatePath -ChildPath 'Modules\SqlInstall\SqlInstall.psd1') -Force -ErrorAction Stop

    function Invoke-InSqlInstall {
        param ([scriptblock]$ScriptBlock, [hashtable]$Parameters = @{})
        InModuleScope -ModuleName 'SqlInstall' -Parameters $Parameters -ScriptBlock $ScriptBlock
    }
}

AfterAll {
    Remove-Module -Name 'SqlInstall', 'SqlInstallTestStub' -Force -ErrorAction SilentlyContinue
}

Describe 'Built-in install steps' -Tag 'Unit' {
    Context 'Prerequisite' {
        BeforeAll {
            $script:nodeInfo = {
                param ([int]$Build = 20348, [string[]]$Letter = @('C', 'S'), [long]$FreeGB = 50, [bool]$PendingReboot = $false)
                [pscustomobject]@{
                    OsBuild           = $Build
                    OsCaption         = 'Windows Server'
                    LogicalProcessors = 8
                    PendingReboot     = $PendingReboot
                    Volumes           = @($Letter | ForEach-Object -Process { [pscustomobject]@{ Letter = $_; FreeGB = $FreeGB; SizeGB = 100 } })
                }
            }
        }

        It 'Passes on a node that meets every prerequisite' {
            $context = New-SqlInstallTestContext
            Invoke-InSqlInstall -Parameters @{ Context = $context; Info = (& $script:nodeInfo) } -ScriptBlock {
                param ($Context, $Info)
                Mock -CommandName Get-SqlInstallNodeInfo -MockWith { $Info }
                Mock -CommandName Get-SqlStepPrerequisitePortUser -MockWith { }
                Test-SqlStepPrerequisite -Context $Context | Should -BeTrue
            }
        }

        It 'Stops with the reason when <Name>' -ForEach @(
            @{ Name = 'the build is too old'; Info = @{ Build = 9600 }; Message = '*needs Windows build 14393*' }
            @{ Name = 'a path drive is missing'; Info = @{ Letter = @('C') }; Message = '*Drive S: for dataPath does not exist*' }
            @{ Name = 'drive C: is nearly full'; Info = @{ FreeGB = 2 }; Message = '*Drive C: has 2 GB free*' }
        ) {
            $context = New-SqlInstallTestContext
            Invoke-InSqlInstall -Parameters @{ Context = $context; Info = (& $script:nodeInfo @Info); Message = $Message } -ScriptBlock {
                param ($Context, $Info, $Message)
                Mock -CommandName Get-SqlInstallNodeInfo -MockWith { $Info }
                Mock -CommandName Get-SqlStepPrerequisitePortUser -MockWith { }
                Test-SqlStepPrerequisite -Context $Context | Should -BeFalse
                { Set-SqlStepPrerequisite -Context $Context } | Should -Throw $Message
            }
        }

        It 'Asks for a restart when only a restart is pending' {
            $context = New-SqlInstallTestContext
            Invoke-InSqlInstall -Parameters @{ Context = $context; Info = (& $script:nodeInfo -PendingReboot $true) } -ScriptBlock {
                param ($Context, $Info)
                Mock -CommandName Get-SqlInstallNodeInfo -MockWith { $Info }
                Mock -CommandName Get-SqlStepPrerequisitePortUser -MockWith { }
                (Set-SqlStepPrerequisite -Context $Context).RebootRequired | Should -BeTrue
            }
        }

        It 'Stops when another instance listens on the TCP port' {
            $context = New-SqlInstallTestContext -Settings @{ instanceName = 'VA'; tcpPort = 1433 }
            Invoke-InSqlInstall -Parameters @{ Context = $context; Info = (& $script:nodeInfo) } -ScriptBlock {
                param ($Context, $Info)
                Mock -CommandName Get-SqlInstallNodeInfo -MockWith { $Info }
                Mock -CommandName Get-SqlStepPrerequisitePortUser -MockWith { [pscustomobject]@{ ProcessId = 4321; ProcessName = 'sqlservr'; ServiceName = @('MSSQLSERVER') } } -ParameterFilter { $Port -eq 1433 }

                Test-SqlStepPrerequisite -Context $Context | Should -BeFalse
                { Set-SqlStepPrerequisite -Context $Context } | Should -Throw '*TCP port 1433 is already in use by service MSSQLSERVER (sqlservr, process 4321); choose another port*'
            }
        }

        It 'Names a program without a service that listens on the TCP port' {
            $context = New-SqlInstallTestContext
            Invoke-InSqlInstall -Parameters @{ Context = $context; Info = (& $script:nodeInfo) } -ScriptBlock {
                param ($Context, $Info)
                Mock -CommandName Get-SqlInstallNodeInfo -MockWith { $Info }
                Mock -CommandName Get-SqlStepPrerequisitePortUser -MockWith { [pscustomobject]@{ ProcessId = 77; ProcessName = 'node'; ServiceName = @() } }

                { Set-SqlStepPrerequisite -Context $Context } | Should -Throw '*TCP port 14330 is already in use by node (process 77)*'
            }
        }

        It 'Stops before setup when a chosen tool has no source' {
            $context = New-SqlInstallTestContext -Settings @{ optionalTools = @('WhoIsActive') }
            Invoke-InSqlInstall -Parameters @{ Context = $context; Info = (& $script:nodeInfo) } -ScriptBlock {
                param ($Context, $Info)
                Mock -CommandName Get-SqlInstallNodeInfo -MockWith { $Info }
                Mock -CommandName Get-SqlStepPrerequisitePortUser -MockWith { }
                Mock -CommandName Get-SqlStepOptionalToolSource -MockWith { [pscustomobject]@{ Tool = 'WhoIsActive'; LocalFile = $null; Problem = 'WhoIsActive has no source.' } }

                Test-SqlStepPrerequisite -Context $Context | Should -BeFalse
                { Set-SqlStepPrerequisite -Context $Context } | Should -Throw 'WhoIsActive has no source.'
            }
        }

        It 'Passes on a rerun when the instance itself listens on the TCP port (<Instance>)' -ForEach @(
            @{ Instance = 'MSSQLSERVER'; Service = 'MSSQLSERVER' }
            @{ Instance = 'VA'; Service = 'MSSQL$VA' }
        ) {
            $context = New-SqlInstallTestContext -Settings @{ instanceName = $Instance }
            Invoke-InSqlInstall -Parameters @{ Context = $context; Info = (& $script:nodeInfo); Service = $Service } -ScriptBlock {
                param ($Context, $Info, $Service)
                Mock -CommandName Get-SqlInstallNodeInfo -MockWith { $Info }
                Mock -CommandName Get-SqlStepPrerequisitePortUser -MockWith { [pscustomobject]@{ ProcessId = 4321; ProcessName = 'sqlservr'; ServiceName = @($Service) } }

                Test-SqlStepPrerequisite -Context $Context | Should -BeTrue
            }
        }
    }

    Context 'AllocationUnit' {
        It 'Applies only when the definition asks for the check' {
            $on = New-SqlInstallTestContext -Settings @{ checkAllocationUnit = $true }
            $off = New-SqlInstallTestContext
            Invoke-InSqlInstall -Parameters @{ On = $on; Off = $off } -ScriptBlock {
                param ($On, $Off)
                Test-SqlStepAllocationUnitApplicable -Context $On | Should -BeTrue
                Test-SqlStepAllocationUnitApplicable -Context $Off | Should -BeFalse
            }
        }

        It 'Warns about path volumes without 64 KB and never formats' {
            $context = New-SqlInstallTestContext -Settings @{ checkAllocationUnit = $true; dataPath = 'D:\Data'; logPath = 'L:\Log'; tempDbPath = 'D:\TempDB' }
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Test-DbaDiskAllocation -MockWith {
                    [pscustomobject]@{ DiskName = 'D:\'; BlockSize = 65536 }
                    [pscustomobject]@{ DiskName = 'L:\'; BlockSize = 4096 }
                }

                Test-SqlStepAllocationUnit -Context $Context | Should -BeFalse
                $result = Set-SqlStepAllocationUnit -Context $Context

                $result.Status | Should -Be 'Warning'
                $result.Message | Should -BeLike '*L: (4 KB)*'
                $result.Message | Should -Not -BeLike '*D:*'
                Should -Invoke -CommandName Test-DbaDiskAllocation -ParameterFilter { $NoSqlCheck } -Times 2 -Exactly
            }
        }

        It 'Passes when every path volume uses 64 KB' {
            $context = New-SqlInstallTestContext -Settings @{ checkAllocationUnit = $true; dataPath = 'D:\Data'; logPath = 'D:\Log'; tempDbPath = 'D:\TempDB' }
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Test-DbaDiskAllocation -MockWith { [pscustomobject]@{ DiskName = 'D:\'; BlockSize = 65536 } }

                Test-SqlStepAllocationUnit -Context $Context | Should -BeTrue
            }
        }
    }

    Context 'GmsaRetrieval' {
        It 'Names the gMSA the node cannot retrieve' {
            $context = New-SqlInstallTestContext -Settings @{ agentAccount = @{ type = 'Virtual' } }
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Test-SqlInstallGmsa -MockWith { $false }
                Test-SqlStepGmsaRetrievalApplicable -Context $Context | Should -BeTrue
                Test-SqlStepGmsaRetrieval -Context $Context | Should -BeFalse
                { Set-SqlStepGmsaRetrieval -Context $Context } | Should -Throw '*CONTOSO\sqldev01$*PrincipalsAllowedToRetrieveManagedPassword*'
            }
        }

        It 'Does not apply without a gMSA' {
            $context = New-SqlInstallTestContext -Settings @{ engineAccount = @{ type = 'Virtual' }; agentAccount = @{ type = 'Virtual' } }
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Test-SqlStepGmsaRetrievalApplicable -Context $Context | Should -BeFalse
                Test-SqlStepAdPowerShellApplicable -Context $Context | Should -BeFalse
            }
        }
    }

    Context 'InstallMedia' {
        It 'Does not apply in media mode CredSSP' {
            $context = New-SqlInstallTestContext -Settings @{ mediaMode = 'CredSSP' }
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Test-SqlStepInstallMediaApplicable -Context $Context | Should -BeFalse
            }
        }

        It 'Finds a missing or different file and copies setup and updates to the node' {
            $context = New-SqlInstallTestContext -Settings @{ updatePath = '\\fileserver\media\SQL2022-CU' }
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Get-SqlInstallSourceFileHash -MockWith { @{ 'setup.exe' = 'AA'; 'x64\setup.dll' = 'BB' } }
                Mock -CommandName Get-SqlInstallNodeFileHash -MockWith { @{ 'setup.exe' = 'AA'; 'x64\setup.dll' = 'CC' } }
                Mock -CommandName Copy-SqlInstallMedia -MockWith { }

                Test-SqlStepInstallMedia -Context $Context | Should -BeFalse
                $null = Set-SqlStepInstallMedia -Context $Context

                Should -Invoke -CommandName Copy-SqlInstallMedia -Times 1 -Exactly -ParameterFilter { $Source -eq '\\fileserver\media\SQL2022' -and $Destination -eq 'C:\SqlInstallWizard\Media\SQL2022\Setup' }
                Should -Invoke -CommandName Copy-SqlInstallMedia -Times 1 -Exactly -ParameterFilter { $Source -eq '\\fileserver\media\SQL2022-CU' -and $Destination -eq 'C:\SqlInstallWizard\Media\SQL2022\Updates' }
            }
        }

        It 'Passes when every file has the same hash and hashes the share once' {
            $context = New-SqlInstallTestContext
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Get-SqlInstallSourceFileHash -MockWith { @{ 'setup.exe' = 'AA' } }
                Mock -CommandName Get-SqlInstallNodeFileHash -MockWith { @{ 'setup.exe' = 'AA'; 'extra.log' = 'DD' } }

                Test-SqlStepInstallMedia -Context $Context | Should -BeTrue
                Test-SqlStepInstallMedia -Context $Context | Should -BeTrue
                Should -Invoke -CommandName Get-SqlInstallSourceFileHash -Times 1 -Exactly
            }
        }
    }

    Context 'Instance' {
        It 'Builds setup options from the settings, without password for a gMSA, and TempDB files from the real cores' {
            $gmsa = [pscredential]::new('CONTOSO\sqldev01$', [securestring]::new())
            $secrets = [pscustomobject]@{ Engine = $gmsa; Agent = $gmsa; Sa = $null; ProductKey = $null }
            $context = New-SqlInstallTestContext -Settings @{ instanceName = 'PAYROLL'; features = @('Engine', 'FullText'); sysadminGroups = @('CONTOSO\SQL-Admins', 'CONTOSO\DBA') } -Secrets $secrets
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Get-SqlInstallNodeInfo -MockWith { [pscustomobject]@{ LogicalProcessors = 16 } }

                $option = Get-SqlStepInstanceOption -Context $Context

                $option.FEATURES | Should -Be 'SQLENGINE,FULLTEXT'
                $option.INSTANCENAME | Should -Be 'PAYROLL'
                $option.SQLSYSADMINACCOUNTS | Should -Be @('CONTOSO\SQL-Admins', 'CONTOSO\DBA')
                $option.SQLTEMPDBFILECOUNT | Should -Be '8'
                $option.SQLSVCACCOUNT | Should -Be 'CONTOSO\sqldev01$'
                $option.AGTSVCACCOUNT | Should -Be 'CONTOSO\sqldev01$'
                $option.Contains('SQLSVCPASSWORD') | Should -BeFalse
                $option.Contains('SAPWD') | Should -BeFalse
                $option.PID | Should -Be '22222-00000-00000-00000-00000'
                $option.UPDATEENABLED | Should -Be 'False'
                $option.SQLUSERDBDIR | Should -Be 'S:\MSSQL\Data'
            }
        }

        It 'Passes domain user and sa passwords, the product key, updates, and an explicit TempDB file count' {
            $secure = { param ($Text) [System.Net.NetworkCredential]::new('', $Text).SecurePassword }
            $secrets = [pscustomobject]@{
                Engine     = [pscredential]::new('CONTOSO\svc-sql', (& $secure 'engine-secret'))
                Agent      = [pscredential]::new('CONTOSO\svc-agent', (& $secure 'agent-secret'))
                Sa         = [pscredential]::new('sa', (& $secure 'sa-secret'))
                ProductKey = & $secure 'AAAAA-BBBBB'
            }
            $context = New-SqlInstallTestContext -Settings @{ edition = 'Standard'; tempDbFileCount = 4; updatePath = '\\fileserver\media\SQL2022-CU' } -Origin @{ tempDbFileCount = 'Definition' } -Secrets $secrets
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Get-SqlInstallNodeInfo -MockWith { throw 'not expected' }

                $option = Get-SqlStepInstanceOption -Context $Context

                $option.SQLSVCPASSWORD | Should -BeExactly 'engine-secret'
                $option.AGTSVCPASSWORD | Should -BeExactly 'agent-secret'
                $option.SECURITYMODE | Should -Be 'SQL'
                $option.SAPWD | Should -BeExactly 'sa-secret'
                $option.PID | Should -Be 'AAAAA-BBBBB'
                $option.SQLTEMPDBFILECOUNT | Should -Be '4'
                $option.UPDATEENABLED | Should -Be 'True'
                $option.UPDATESOURCE | Should -Be 'C:\SqlInstallWizard\Media\SQL2022\Updates'
            }
        }

        It 'Gives Express no agent options' {
            $context = New-SqlInstallTestContext -Settings @{ edition = 'Express' }
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Get-SqlInstallNodeInfo -MockWith { [pscustomobject]@{ LogicalProcessors = 2 } }

                $option = Get-SqlStepInstanceOption -Context $Context

                @($option.Keys | Where-Object -FilterScript { $_ -like 'AGT*' }) | Should -BeNullOrEmpty
                $option.PID | Should -Be '11111-00000-00000-00000-00000'
            }
        }

        It 'Asks for a restart when setup returns <ExitCode>' -ForEach @(
            @{ ExitCode = '0'; Reboot = $false }
            @{ ExitCode = '3010'; Reboot = $true }
        ) {
            $context = New-SqlInstallTestContext
            Invoke-InSqlInstall -Parameters @{ Context = $context; ExitCode = $ExitCode; Reboot = $Reboot } -ScriptBlock {
                param ($Context, $ExitCode, $Reboot)
                Mock -CommandName Get-SqlStepInstanceOption -MockWith { [ordered]@{ ACTION = 'Install' } }
                Mock -CommandName Invoke-SqlInstallSetup -MockWith { [pscustomobject]@{ Result = $ExitCode; ExitMessage = 'Passed'; SummaryPath = 'C:\Summary.txt' } }

                (Set-SqlStepInstance -Context $Context).RebootRequired | Should -Be $Reboot
                Should -Invoke -CommandName Invoke-SqlInstallSetup -Times 1 -Exactly -ParameterFilter { $Option.ACTION -eq 'Install' }
            }
        }

        It 'Stops with the exit code and message of a failed setup' {
            $context = New-SqlInstallTestContext
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Get-SqlStepInstanceOption -MockWith { [ordered]@{ ACTION = 'Install' } }
                Mock -CommandName Invoke-SqlInstallSetup -MockWith { [pscustomobject]@{ Result = '-2061762559'; ExitMessage = 'Access is denied.'; SummaryPath = 'C:\Summary.txt' } }

                { Set-SqlStepInstance -Context $Context } | Should -Throw '*exit code -2061762559: Access is denied.*C:\Summary.txt*'
            }
        }
    }

    Context 'Setup configuration file and runner' {
        It 'Writes quoted options in order and lists as separate quoted values' {
            Invoke-InSqlInstall -ScriptBlock {
                $text = ConvertTo-SqlInstallSetupIni -Option ([ordered]@{ ACTION = 'Install'; SQLSYSADMINACCOUNTS = [string[]]@('CONTOSO\A', 'CONTOSO\B C'); SQLSVCACCOUNT = 'CONTOSO\x$' })

                $text | Should -BeExactly "[OPTIONS]`r`nACTION=`"Install`"`r`nSQLSYSADMINACCOUNTS=`"CONTOSO\A`" `"CONTOSO\B C`"`r`nSQLSVCACCOUNT=`"CONTOSO\x$`"`r`n"
            }
        }

        It 'Refuses a value with <Name>' -ForEach @(
            @{ Name = 'a double quote'; Value = 'pa"ss' }
            @{ Name = 'a line break'; Value = "pa`nss" }
        ) {
            Invoke-InSqlInstall -Parameters @{ Value = $Value } -ScriptBlock {
                param ($Value)
                { ConvertTo-SqlInstallSetupIni -Option ([ordered]@{ SAPWD = $Value }) } | Should -Throw '*SAPWD*cannot hold.'
            }
        }

        It 'Sends the configuration file and setup.exe of the node media to the node session' {
            $context = New-SqlInstallTestContext
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Invoke-Command -RemoveParameterType Session -MockWith { [pscustomobject]@{ Result = '0'; ExitMessage = 'Passed'; SummaryPath = 'x' } }

                $result = Invoke-SqlInstallSetup -Context $Context -Option ([ordered]@{ ACTION = 'Install' })

                $result.Result | Should -Be '0'
                Should -Invoke -CommandName Invoke-Command -Times 1 -Exactly -ParameterFilter {
                    $Session -eq 'session' -and $ArgumentList[0] -eq "[OPTIONS]`r`nACTION=`"Install`"`r`n" -and
                    $ArgumentList[1] -eq 'C:\SqlInstallWizard\Media\SQL2022\Setup\setup.exe' -and $ArgumentList[2] -eq '160' -and $ArgumentList[3] -eq 90
                }
            }
        }
    }

    Context 'Network' {
        It 'Sets the port, restarts the engine at once, and creates the firewall rule' {
            $context = New-SqlInstallTestContext
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Get-SqlInstallTcpPort -MockWith { [pscustomobject]@{ TcpPort = ''; TcpDynamicPorts = '0' } }
                Mock -CommandName Get-DbaFirewallRule -MockWith { }
                Mock -CommandName Set-DbaTcpPort -MockWith { }
                Mock -CommandName Restart-DbaService -MockWith { }
                Mock -CommandName New-DbaFirewallRule -MockWith { }

                Test-SqlStepNetwork -Context $Context | Should -BeFalse
                $null = Set-SqlStepNetwork -Context $Context
                Should -Invoke -CommandName Set-DbaTcpPort -Times 1 -Exactly -ParameterFilter { $SqlInstance -eq 'SQLN1' -and $Port -eq 14330 }
                Should -Invoke -CommandName Restart-DbaService -Times 1 -Exactly -ParameterFilter { $Type -eq 'Engine' }
                Should -Invoke -CommandName New-DbaFirewallRule -Times 1 -Exactly -ParameterFilter { $Type -eq 'Engine' }
            }
        }

        It 'Passes with the static port and the rule in place' {
            $context = New-SqlInstallTestContext
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Get-SqlInstallTcpPort -MockWith { [pscustomobject]@{ TcpPort = '14330'; TcpDynamicPorts = '' } }
                Mock -CommandName Get-DbaFirewallRule -MockWith { [pscustomobject]@{ DisplayName = 'SQL Server default instance' } }

                Test-SqlStepNetwork -Context $Context | Should -BeTrue
            }
        }
    }
    Context 'Spn' {
        It 'Reports the setspn commands when the run identity cannot register an SPN' {
            $context = New-SqlInstallTestContext -Settings @{ registerSpn = $true }
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Test-DbaSpn -MockWith { [pscustomobject]@{ InstanceName = 'MSSQLSERVER'; IsSet = $false; RequiredSPN = 'MSSQLSvc/SQLN1.contoso.com:14330'; InstanceServiceAccount = 'CONTOSO\sqldev01$' } }
                Mock -CommandName Set-DbaSpn -MockWith { throw 'Insufficient access rights' }
                Mock -CommandName Get-SqlStepSpnHolder -MockWith { }

                $result = Set-SqlStepSpn -Context $Context

                $result.Status | Should -Be 'Warning'
                $result.Message | Should -BeLike '*may lack the rights*setspn -S MSSQLSvc/SQLN1.contoso.com:14330 CONTOSO\sqldev01$*'
            }
        }

        It 'Fails with the account that holds an SPN when Set-DbaSpn returns IsSet false without throwing' {
            $context = New-SqlInstallTestContext -Settings @{ registerSpn = $true }
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Test-DbaSpn -MockWith { [pscustomobject]@{ InstanceName = 'MSSQLSERVER'; IsSet = $false; RequiredSPN = 'MSSQLSvc/SQLN1.contoso.com:14330'; InstanceServiceAccount = 'CONTOSO\sqldev01$' } }
                Mock -CommandName Set-DbaSpn -MockWith { [pscustomobject]@{ Name = $SPN; ServiceAccount = $ServiceAccount; IsSet = $false; Notes = 'Failed to add SPN' } }
                Mock -CommandName Get-SqlStepSpnHolder -MockWith { 'SQLN1$' }

                $failure = { Set-SqlStepSpn -Context $Context } | Should -Throw -PassThru

                $failure.Exception.Message | Should -BeLike '*MSSQLSvc/SQLN1.contoso.com:14330 is registered on SQLN1$, so AD refuses it for CONTOSO\sqldev01$*Cannot generate SSPI context*'
                $failure.Exception.Message | Should -BeLike '*setspn -D MSSQLSvc/SQLN1.contoso.com:14330 SQLN1$; setspn -S MSSQLSvc/SQLN1.contoso.com:14330 CONTOSO\sqldev01$*'
            }
        }

        It 'Reports nothing when Set-DbaSpn registers every SPN' {
            $context = New-SqlInstallTestContext -Settings @{ registerSpn = $true }
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Test-DbaSpn -MockWith { [pscustomobject]@{ InstanceName = 'MSSQLSERVER'; IsSet = $false; RequiredSPN = 'MSSQLSvc/SQLN1.contoso.com:14330'; InstanceServiceAccount = 'CONTOSO\sqldev01$' } }
                Mock -CommandName Set-DbaSpn -MockWith { [pscustomobject]@{ Name = $SPN; ServiceAccount = $ServiceAccount; IsSet = $true } }
                Mock -CommandName Get-SqlStepSpnHolder -MockWith { throw 'must not search AD' }

                (Set-SqlStepSpn -Context $Context).Count | Should -Be 0
            }
        }

        It 'Expects the SPNs of <ServiceAccount> on <Expected>' -ForEach @(
            @{ ServiceAccount = 'CONTOSO\sqldev01$'; Expected = 'sqldev01$' }
            @{ ServiceAccount = 'CONTOSO\svc-sql'; Expected = 'svc-sql' }
            @{ ServiceAccount = 'NT Service\MSSQL$VA'; Expected = 'SQLN1$' }
            @{ ServiceAccount = 'LocalSystem'; Expected = 'SQLN1$' }
        ) {
            $context = New-SqlInstallTestContext
            Invoke-InSqlInstall -Parameters @{ Context = $context; ServiceAccount = $ServiceAccount; Expected = $Expected } -ScriptBlock {
                param ($Context, $ServiceAccount, $Expected)
                Get-SqlStepSpnAccountName -Context $Context -ServiceAccount $ServiceAccount | Should -Be $Expected
            }
        }
    }

    Context 'ResourceSetting' {
        BeforeAll {
            $script:configured = {
                param ([long]$Memory, [long]$MaxDop, [long]$Cost = 5)
                @(
                    [pscustomobject]@{ Name = 'MaxServerMemory'; ConfiguredValue = $Memory }
                    [pscustomobject]@{ Name = 'MaxDegreeOfParallelism'; ConfiguredValue = $MaxDop }
                    [pscustomobject]@{ Name = 'CostThresholdForParallelism'; ConfiguredValue = $Cost }
                )
            }
        }

        It 'Recomputes computed values from the real hardware and sets only what differs' {
            $context = New-SqlInstallTestContext
            Invoke-InSqlInstall -Parameters @{ Context = $context; Configured = (& $script:configured -Memory 2147483647 -MaxDop 4) } -ScriptBlock {
                param ($Context, $Configured)
                Mock -CommandName Connect-SqlInstallInstance -MockWith { 'connection' }
                Mock -CommandName Test-DbaMaxMemory -MockWith { [pscustomobject]@{ RecommendedValue = 25600 } }
                Mock -CommandName Test-DbaMaxDop -MockWith { [pscustomobject]@{ RecommendedMaxDop = 4 } }
                Mock -CommandName Get-DbaSpConfigure -MockWith { $Configured }
                Mock -CommandName Set-DbaMaxMemory -MockWith { }
                Mock -CommandName Set-DbaMaxDop -MockWith { }

                Test-SqlStepResourceSetting -Context $Context | Should -BeFalse
                $null = Set-SqlStepResourceSetting -Context $Context

                Should -Invoke -CommandName Set-DbaMaxMemory -Times 1 -Exactly -ParameterFilter { $Max -eq 25600 -and $SqlInstance -eq 'connection' }
                Should -Invoke -CommandName Set-DbaMaxDop -Times 0 -Exactly
            }
        }

        It 'Keeps explicit values and caps Express at 1410 MB' {
            $context = New-SqlInstallTestContext -Settings @{ edition = 'Express'; maxMemoryMB = 4096; maxDop = 2; costThreshold = 50 } -Origin @{ maxMemoryMB = 'Definition'; maxDop = 'Definition' }
            Invoke-InSqlInstall -Parameters @{ Context = $context; Configured = (& $script:configured -Memory 1410 -MaxDop 2 -Cost 50) } -ScriptBlock {
                param ($Context, $Configured)
                Mock -CommandName Connect-SqlInstallInstance -MockWith { 'connection' }
                Mock -CommandName Test-DbaMaxMemory -MockWith { throw 'not expected' }
                Mock -CommandName Test-DbaMaxDop -MockWith { throw 'not expected' }
                Mock -CommandName Get-DbaSpConfigure -MockWith { $Configured }

                $target = Get-SqlStepResourceSettingTarget -Context $Context
                $target.MaxServerMemory | Should -Be 1410
                $target.CostThresholdForParallelism | Should -Be 50
                Test-SqlStepResourceSetting -Context $Context | Should -BeTrue
            }
        }
    }

    Context 'ServiceRestart' {
        It 'Restarts only the engine for Express and clears the flag' {
            $context = New-SqlInstallTestContext -Settings @{ edition = 'Express' }
            $context.State.RestartSqlService = $true
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Restart-DbaService -MockWith { }

                Test-SqlStepServiceRestart -Context $Context | Should -BeFalse
                $null = Set-SqlStepServiceRestart -Context $Context

                Test-SqlStepServiceRestart -Context $Context | Should -BeTrue
                Should -Invoke -CommandName Restart-DbaService -Times 1 -Exactly -ParameterFilter { ($Type -join ',') -eq 'Engine' }
            }
        }
    }

    Context 'OptionalTool' {
        It 'Installs only the tools that are missing' {
            $context = New-SqlInstallTestContext -Settings @{ optionalTools = @('MaintenanceSolution', 'WhoIsActive') }
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Connect-SqlInstallInstance -MockWith { 'connection' }
                Mock -CommandName Invoke-DbaQuery -ParameterFilter { $SqlParameter.Name -eq 'dbo.CommandExecute' } -MockWith { 1234 }
                Mock -CommandName Invoke-DbaQuery -ParameterFilter { $SqlParameter.Name -eq 'dbo.sp_WhoIsActive' } -MockWith { [System.DBNull]::Value }
                Mock -CommandName Install-DbaMaintenanceSolution -MockWith { }
                Mock -CommandName Install-DbaWhoIsActive -MockWith { }
                Mock -CommandName Get-DbatoolsConfigValue -MockWith { 'TestDrive:\dbatools' }
                Mock -CommandName Test-SqlStepOptionalToolGitHub -MockWith { $true }

                Test-SqlStepOptionalTool -Context $Context | Should -BeFalse
                (Set-SqlStepOptionalTool -Context $Context).Message | Should -Be 'Installed WhoIsActive.'
                Should -Invoke -CommandName Install-DbaWhoIsActive -Times 1 -Exactly -ParameterFilter { $Database -eq 'master' -and -not $LocalFile }
                Should -Invoke -CommandName Install-DbaMaintenanceSolution -Times 0 -Exactly
            }
        }

        It 'Installs from the archive in toolsPath' {
            $toolsPath = Join-Path -Path $TestDrive -ChildPath 'tools'
            $null = New-Item -Path $toolsPath -ItemType Directory -Force
            Set-Content -LiteralPath (Join-Path -Path $toolsPath -ChildPath 'FirstResponderKit.zip') -Value 'zip'
            $context = New-SqlInstallTestContext -Settings @{ optionalTools = @('FirstResponderKit'); toolsPath = $toolsPath }
            Invoke-InSqlInstall -Parameters @{ Context = $context; Expected = (Join-Path -Path $toolsPath -ChildPath 'FirstResponderKit.zip') } -ScriptBlock {
                param ($Context, $Expected)
                Mock -CommandName Connect-SqlInstallInstance -MockWith { 'connection' }
                Mock -CommandName Invoke-DbaQuery -MockWith { [System.DBNull]::Value }
                Mock -CommandName Install-DbaFirstResponderKit -MockWith { }
                Mock -CommandName Test-SqlStepOptionalToolGitHub -MockWith { throw 'GitHub must not be asked when toolsPath is set.' }

                (Set-SqlStepOptionalTool -Context $Context).Message | Should -Be 'Installed FirstResponderKit.'
                Should -Invoke -CommandName Install-DbaFirstResponderKit -Times 1 -Exactly -ParameterFilter { $LocalFile -eq $Expected }
            }
        }

        It 'Finds no source for <Case>' -ForEach @(
            @{ Case = 'a missing archive in toolsPath'; Settings = @{ optionalTools = @('WhoIsActive'); toolsPath = 'TestDrive:\empty' }; GitHub = $true; Message = 'The archive TestDrive:\empty\WhoIsActive.zip for WhoIsActive is missing*' }
            @{ Case = 'a download without GitHub or a cached copy'; Settings = @{ optionalTools = @('WhoIsActive') }; GitHub = $false; Message = 'WhoIsActive is downloaded from GitHub, but the run host cannot reach github.com*set Tool archives in step 8*' }
        ) {
            $context = New-SqlInstallTestContext -Settings $Settings
            Invoke-InSqlInstall -Parameters @{ Context = $context; GitHub = $GitHub; Message = $Message } -ScriptBlock {
                param ($Context, $GitHub, $Message)
                Mock -CommandName Get-DbatoolsConfigValue -MockWith { 'TestDrive:\dbatools' }
                Mock -CommandName Test-SqlStepOptionalToolGitHub -MockWith { $GitHub }
                Mock -CommandName Connect-SqlInstallInstance -MockWith { 'connection' }
                Mock -CommandName Invoke-DbaQuery -MockWith { [System.DBNull]::Value }
                Mock -CommandName Install-DbaWhoIsActive -MockWith { }

                (Get-SqlStepOptionalToolSource -Context $Context).Problem | Should -BeLike $Message
                { Set-SqlStepOptionalTool -Context $Context } | Should -Throw $Message
                Should -Invoke -CommandName Install-DbaWhoIsActive -Times 0 -Exactly
            }
        }

        It 'Needs no source for <Case>' -ForEach @(
            @{ Case = 'the maintenance solution, which ships with dbatools'; Tool = 'MaintenanceSolution'; Cached = $false }
            @{ Case = 'a tool in the dbatools cache'; Tool = 'WhoIsActive'; Cached = $true }
        ) {
            if ($Cached) {
                $null = New-Item -Path (Join-Path -Path $TestDrive -ChildPath 'dbatools\WhoIsActive') -ItemType Directory -Force
            }
            $context = New-SqlInstallTestContext -Settings @{ optionalTools = @($Tool) }
            Invoke-InSqlInstall -Parameters @{ Context = $context; Data = (Join-Path -Path $TestDrive -ChildPath 'dbatools') } -ScriptBlock {
                param ($Context, $Data)
                Mock -CommandName Get-DbatoolsConfigValue -MockWith { $Data }
                Mock -CommandName Test-SqlStepOptionalToolGitHub -MockWith { $false }

                $source = Get-SqlStepOptionalToolSource -Context $Context
                $source.Problem | Should -BeNullOrEmpty
                $source.LocalFile | Should -BeNullOrEmpty
                Should -Invoke -CommandName Test-SqlStepOptionalToolGitHub -Times 0 -Exactly
            }
        }

        It 'Asks GitHub once per node run' {
            $context = New-SqlInstallTestContext
            $context.Cache['GitHubReachable'] = $false
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Test-SqlStepOptionalToolGitHub -Context $Context | Should -BeFalse
            }
        }
    }

    Context 'TlsCertificate and ErrorLog' {
        It 'Trusts the self-signed certificate only without a configured TLS certificate (<Thumbprint>)' -ForEach @(
            @{ Thumbprint = ''; Trust = $true }
            @{ Thumbprint = 'ABCDEF0123456789ABCDEF0123456789ABCDEF01'; Trust = $false }
        ) {
            $context = New-SqlInstallTestContext -Settings @{ tlsThumbprint = $Thumbprint }
            Invoke-InSqlInstall -Parameters @{ Context = $context; Trust = $Trust } -ScriptBlock {
                param ($Context, $Trust)
                Mock -CommandName Connect-DbaInstance -MockWith { 'connection' }

                Connect-SqlInstallInstance -Context $Context | Should -Be 'connection'
                Should -Invoke -CommandName Connect-DbaInstance -Times 1 -Exactly -ParameterFilter { $SqlInstance -eq 'SQLN1,14330' -and [bool]$TrustServerCertificate -eq $Trust }
            }
        }
        It 'Do not apply without a thumbprint or an error log count' {
            $context = New-SqlInstallTestContext
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Test-SqlStepTlsCertificateApplicable -Context $Context | Should -BeFalse
                Test-SqlStepErrorLogApplicable -Context $Context | Should -BeFalse
            }
        }

        It 'Binds the certificate and restarts the engine at once' {
            $context = New-SqlInstallTestContext -Settings @{ tlsThumbprint = 'ABCDEF0123456789ABCDEF0123456789ABCDEF01' }
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Get-DbaNetworkCertificate -MockWith { [pscustomobject]@{ Thumbprint = $null } }
                Mock -CommandName Set-DbaNetworkCertificate -MockWith { }
                Mock -CommandName Restart-DbaService -MockWith { }

                Test-SqlStepTlsCertificate -Context $Context | Should -BeFalse
                $null = Set-SqlStepTlsCertificate -Context $Context
                Should -Invoke -CommandName Restart-DbaService -Times 1 -Exactly -ParameterFilter { $Type -eq 'Engine' }
                Should -Invoke -CommandName Set-DbaNetworkCertificate -Times 1 -Exactly -ParameterFilter { $Thumbprint -eq 'ABCDEF0123456789ABCDEF0123456789ABCDEF01' }
            }
        }
    }
}
