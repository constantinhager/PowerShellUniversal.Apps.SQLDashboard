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

        It 'Stops before setup when the SSMS layout is older than the required version' {
            $context = New-SqlInstallTestContext -Settings @{ installSsms = $true; ssmsPath = '\\fs\media\SSMS'; ssmsRequiredVersion = '22.13.2' }
            Invoke-InSqlInstall -Parameters @{ Context = $context; Info = (& $script:nodeInfo) } -ScriptBlock {
                param ($Context, $Info)
                Mock -CommandName Get-SqlInstallNodeInfo -MockWith { $Info }
                Mock -CommandName Get-SqlStepPrerequisitePortUser -MockWith { }
                Mock -CommandName Get-SqlStepManagementStudioLayout -MockWith { [pscustomobject]@{ Path = '\\fs\media\SSMS'; Version = [version]'22.12.1'; Problem = $null } }
                Mock -CommandName Get-SqlStepManagementStudioMissingRoot -MockWith { }
                Mock -CommandName Test-SqlStepManagementStudio -MockWith { $false }
                Test-SqlStepPrerequisite -Context $Context | Should -BeFalse
                { Set-SqlStepPrerequisite -Context $Context } | Should -Throw '*holds version 22.12.1, older than the required 22.13.2*layout script from the Software page*'
            }
        }

        It 'Does not stop for an old SSMS layout when the node already has the required SSMS' {
            $context = New-SqlInstallTestContext -Settings @{ installSsms = $true; ssmsPath = '\\fs\media\SSMS'; ssmsRequiredVersion = '22.13.2' }
            Invoke-InSqlInstall -Parameters @{ Context = $context; Info = (& $script:nodeInfo) } -ScriptBlock {
                param ($Context, $Info)
                Mock -CommandName Get-SqlInstallNodeInfo -MockWith { $Info }
                Mock -CommandName Get-SqlStepPrerequisitePortUser -MockWith { }
                Mock -CommandName Get-SqlStepManagementStudioLayout -MockWith { [pscustomobject]@{ Path = '\\fs\media\SSMS'; Version = [version]'22.12.1'; Problem = $null } }
                Mock -CommandName Get-SqlStepManagementStudioMissingRoot -MockWith { 'Microsoft Root Certificate Authority 2011' }
                Mock -CommandName Test-SqlStepManagementStudio -MockWith { $true }
                Test-SqlStepPrerequisite -Context $Context | Should -BeTrue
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
        It 'Derives the SPNs of <Case> from node, domain, instance, and port' -ForEach @(
            @{ Case = 'the default instance'; Instance = 'MSSQLSERVER'; Expected = @('MSSQLSvc/SQLN1.contoso.com', 'MSSQLSvc/SQLN1.contoso.com:14330') }
            @{ Case = 'a named instance'; Instance = 'VA'; Expected = @('MSSQLSvc/SQLN1.contoso.com:VA', 'MSSQLSvc/SQLN1.contoso.com:14330') }
        ) {
            $context = New-SqlInstallTestContext -Settings @{ instanceName = $Instance }
            Invoke-InSqlInstall -Parameters @{ Context = $context; Expected = $Expected } -ScriptBlock {
                param ($Context, $Expected)
                @(Get-SqlStepSpnRequired -Context $Context) | Should -Be $Expected
            }
        }

        It 'Expects the SPNs of a <Type> on <Expected>' -ForEach @(
            @{ Type = 'Gmsa'; Account = @{ type = 'Gmsa'; name = 'CONTOSO\sqldev01$' }; Expected = 'sqldev01$' }
            @{ Type = 'DomainUser'; Account = @{ type = 'DomainUser'; name = 'CONTOSO\svc-sql'; secretName = 'svc' }; Expected = 'svc-sql' }
            @{ Type = 'Virtual'; Account = @{ type = 'Virtual' }; Expected = 'SQLN1$' }
        ) {
            $context = New-SqlInstallTestContext -Settings @{ engineAccount = $Account }
            Invoke-InSqlInstall -Parameters @{ Context = $context; Expected = $Expected } -ScriptBlock {
                param ($Context, $Expected)
                Get-SqlStepSpnAccountName -Context $Context | Should -Be $Expected
            }
        }

        It 'Passes when the account holds every SPN, and words the request for the missing ones' {
            $context = New-SqlInstallTestContext -Settings @{ registerSpn = $true }
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Get-SqlStepSpnHolder -MockWith { 'SQLDEV01$' }
                Test-SqlStepSpn -Context $Context | Should -BeTrue
                Get-SqlStepSpnRequest -Context $Context | Should -BeNullOrEmpty

                Mock -CommandName Get-SqlStepSpnHolder -MockWith { if ($Spn -like '*:14330') { 'sqldev01$' } }
                Test-SqlStepSpn -Context $Context | Should -BeFalse
                Get-SqlStepSpnRequest -Context $Context | Should -Be 'Register MSSQLSvc/SQLN1.contoso.com on sqldev01$.'
            }
        }

        It 'Fails with the account that holds an SPN and the setspn commands, and never removes it' {
            $context = New-SqlInstallTestContext -Settings @{ registerSpn = $true }
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Get-SqlStepSpnHolder -MockWith { if ($Spn -like '*:14330') { 'SQLN1$' } else { 'sqldev01$' } }
                Mock -CommandName Get-SqlInstallDirectoryEntry -MockWith { throw 'must not change AD' }

                $failure = { Set-SqlStepSpn -Context $Context } | Should -Throw -PassThru

                $failure.Exception.Message | Should -BeLike '*MSSQLSvc/SQLN1.contoso.com:14330 is registered on SQLN1$, so AD refuses it for sqldev01$*Cannot generate SSPI context*'
                $failure.Exception.Message | Should -BeLike '*setspn -D MSSQLSvc/SQLN1.contoso.com:14330 SQLN1$; setspn -S MSSQLSvc/SQLN1.contoso.com:14330 sqldev01$*'
            }
        }

        It 'Registers the missing SPNs on the account over LDAP' {
            $context = New-SqlInstallTestContext -Settings @{ registerSpn = $true }
            $entry = [pscustomobject]@{ Properties = @{ servicePrincipalName = [System.Collections.ArrayList]::new() }; Commits = 0 }
            $entry | Add-Member -MemberType ScriptMethod -Name 'CommitChanges' -Value { $this.Commits++ }
            $entry | Add-Member -MemberType ScriptMethod -Name 'RefreshCache' -Value { }
            $entry | Add-Member -MemberType ScriptMethod -Name 'Dispose' -Value { }
            Invoke-InSqlInstall -Parameters @{ Context = $context; Entry = $entry } -ScriptBlock {
                param ($Context, $Entry)
                Mock -CommandName Get-SqlStepSpnHolder -MockWith { }
                Mock -CommandName Search-SqlInstallDirectory -MockWith { [pscustomobject]@{ DistinguishedName = 'CN=sqldev01,CN=Managed Service Accounts,DC=contoso,DC=com' } }
                Mock -CommandName Get-SqlInstallDirectoryEntry -MockWith { $Entry }

                (Set-SqlStepSpn -Context $Context -Confirm:$false).Count | Should -Be 0
                @($Entry.Properties['servicePrincipalName']) | Should -Be @('MSSQLSvc/SQLN1.contoso.com', 'MSSQLSvc/SQLN1.contoso.com:14330')
                Should -Invoke -CommandName Get-SqlInstallDirectoryEntry -Times 1 -Exactly -ParameterFilter { $DistinguishedName -eq 'CN=sqldev01,CN=Managed Service Accounts,DC=contoso,DC=com' }
            }
        }

        It 'Warns with the setspn commands and names Handoff when AD refuses the change' {
            $context = New-SqlInstallTestContext -Settings @{ registerSpn = $true }
            $entry = [pscustomobject]@{ Properties = @{ servicePrincipalName = [System.Collections.ArrayList]::new() } }
            $entry | Add-Member -MemberType ScriptMethod -Name 'CommitChanges' -Value { throw [System.UnauthorizedAccessException]::new('Access is denied.') }
            $entry | Add-Member -MemberType ScriptMethod -Name 'RefreshCache' -Value { $this.Properties['servicePrincipalName'].Clear() }
            $entry | Add-Member -MemberType ScriptMethod -Name 'Dispose' -Value { }
            Invoke-InSqlInstall -Parameters @{ Context = $context; Entry = $entry } -ScriptBlock {
                param ($Context, $Entry)
                Mock -CommandName Get-SqlStepSpnHolder -MockWith { }
                Mock -CommandName Search-SqlInstallDirectory -MockWith { [pscustomobject]@{ DistinguishedName = 'CN=sqldev01,DC=contoso,DC=com' } }
                Mock -CommandName Get-SqlInstallDirectoryEntry -MockWith { $Entry }

                $result = Set-SqlStepSpn -Context $Context -Confirm:$false

                $result.Status | Should -Be 'Warning'
                $result.Message | Should -BeLike '*setspn -S MSSQLSvc/SQLN1.contoso.com sqldev01$; setspn -S MSSQLSvc/SQLN1.contoso.com:14330 sqldev01$*set the team AD to Handoff*'
            }
        }
    }

    Context 'GmsaAccount' {
        BeforeAll {
            $script:computerSid = [System.Security.Principal.SecurityIdentifier]::new('S-1-5-21-1000-2000-3000-1105')
            $script:sidBytes = {
                param ([System.Security.Principal.SecurityIdentifier]$Sid)
                $bytes = [byte[]]::new($Sid.BinaryLength)
                $Sid.GetBinaryForm($bytes, 0)
                , $bytes
            }
            $script:membership = {
                param ([string]$Sid)
                $descriptor = [System.Security.AccessControl.RawSecurityDescriptor]::new("O:SYD:(A;;0x000f01ff;;;$Sid)")
                $bytes = [byte[]]::new($descriptor.BinaryLength)
                $descriptor.GetBinaryForm($bytes, 0)
                , $bytes
            }
            # The node's computer account as the LDAP search of the step returns it.
            $script:computer = [pscustomobject]@{ DistinguishedName = 'CN=SQLN1,OU=Servers,DC=contoso,DC=com'; objectSid = [object[]]@(, (& $script:sidBytes $script:computerSid)) }
        }
        It 'Finds a missing gMSA and asks the AD team to create it in the Managed Service Accounts container' {
            $context = New-SqlInstallTestContext
            Invoke-InSqlInstall -Parameters @{ Context = $context; Computer = $script:computer; Gmsa = $null; Group = @(); InGroup = $false } -ScriptBlock {
                param ($Context, $Computer, $Gmsa, $Group, $InGroup)
                # The mock body sees the step's own variables, so the directory lives in the module's script scope.
                $script:testDirectory = @{ Computer = $Computer; Gmsa = $Gmsa; Group = $Group; InGroup = $InGroup }
                Mock -CommandName Search-SqlInstallDirectory -MockWith { $d = $script:testDirectory; if ($Filter -like '*objectCategory=computer*') { $d.Computer } elseif ($Filter -like '*msDS-GroupManagedServiceAccount*') { if ($d.Gmsa) { $d.Gmsa } } elseif ($Filter -like '*objectCategory=group*') { $d.Group } elseif ($Filter -like '*memberOf:1.2.840.113556.1.4.1941*' -and $d.InGroup) { $d.Computer } }
                Test-SqlStepGmsaAccountApplicable -Context $Context | Should -BeTrue
                Test-SqlStepGmsaAccount -Context $Context | Should -BeFalse
                Get-SqlStepGmsaAccountRequest -Context $Context | Should -Be 'Create the gMSA sqldev01$ in CN=Managed Service Accounts,DC=contoso,DC=com and allow SQLN1$ to retrieve its password.'
            }
        }

        It 'Passes when the gMSA allows the computer account <Case>' -ForEach @(
            @{ Case = 'directly'; Direct = $true }
            @{ Case = 'through a group it belongs to'; Direct = $false }
        ) {
            $context = New-SqlInstallTestContext
            $allowed = if ($Direct) { $script:computerSid.Value } else { 'S-1-5-21-1000-2000-3000-2201' }
            $gmsa = [pscustomobject]@{ DistinguishedName = 'CN=sqldev01,CN=Managed Service Accounts,DC=contoso,DC=com'; 'msDS-GroupMSAMembership' = [object[]]@(, (& $script:membership $allowed)) }
            $group = @([pscustomobject]@{ DistinguishedName = 'CN=SQL Servers,OU=Groups,DC=contoso,DC=com' })
            Invoke-InSqlInstall -Parameters @{ Context = $context; Computer = $script:computer; Gmsa = $gmsa; Group = $group; InGroup = $true } -ScriptBlock {
                param ($Context, $Computer, $Gmsa, $Group, $InGroup)
                # The mock body sees the step's own variables, so the directory lives in the module's script scope.
                $script:testDirectory = @{ Computer = $Computer; Gmsa = $Gmsa; Group = $Group; InGroup = $InGroup }
                Mock -CommandName Search-SqlInstallDirectory -MockWith { $d = $script:testDirectory; if ($Filter -like '*objectCategory=computer*') { $d.Computer } elseif ($Filter -like '*msDS-GroupManagedServiceAccount*') { if ($d.Gmsa) { $d.Gmsa } } elseif ($Filter -like '*objectCategory=group*') { $d.Group } elseif ($Filter -like '*memberOf:1.2.840.113556.1.4.1941*' -and $d.InGroup) { $d.Computer } }
                Test-SqlStepGmsaAccount -Context $Context | Should -BeTrue
            }
        }

        It 'Asks to allow the node when the gMSA exists without it, in the OU of the setting' {
            $context = New-SqlInstallTestContext -Settings @{ gmsaOu = 'OU=SQL,DC=contoso,DC=com' }
            $gmsa = [pscustomobject]@{ DistinguishedName = 'CN=sqldev01,OU=SQL,DC=contoso,DC=com'; 'msDS-GroupMSAMembership' = [object[]]@(, (& $script:membership 'S-1-5-21-1000-2000-3000-9999')) }
            Invoke-InSqlInstall -Parameters @{ Context = $context; Computer = $script:computer; Gmsa = $gmsa; Group = @(); InGroup = $false } -ScriptBlock {
                param ($Context, $Computer, $Gmsa, $Group, $InGroup)
                # The mock body sees the step's own variables, so the directory lives in the module's script scope.
                $script:testDirectory = @{ Computer = $Computer; Gmsa = $Gmsa; Group = $Group; InGroup = $InGroup }
                Mock -CommandName Search-SqlInstallDirectory -MockWith { $d = $script:testDirectory; if ($Filter -like '*objectCategory=computer*') { $d.Computer } elseif ($Filter -like '*msDS-GroupManagedServiceAccount*') { if ($d.Gmsa) { $d.Gmsa } } elseif ($Filter -like '*objectCategory=group*') { $d.Group } elseif ($Filter -like '*memberOf:1.2.840.113556.1.4.1941*' -and $d.InGroup) { $d.Computer } }
                Get-SqlStepGmsaAccountOu -Context $Context | Should -Be 'OU=SQL,DC=contoso,DC=com'
                Get-SqlStepGmsaAccountRequest -Context $Context | Should -Be 'Allow SQLN1$ to retrieve the password of the gMSA sqldev01$.'
            }
        }

        It 'Names Handoff as the way out when the run host has no Active Directory module' {
            $context = New-SqlInstallTestContext
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Get-Module -ParameterFilter { $ListAvailable } -MockWith { }
                { Set-SqlStepGmsaAccount -Context $Context -Confirm:$false } | Should -Throw '*RSAT-AD-PowerShell*set the team AD to Handoff*'
            }
        }

        It 'Creates the missing gMSA in the OU for every node with the AD module of the run host' {
            $context = New-SqlInstallTestContext
            Invoke-InSqlInstall -Parameters @{ Context = $context; Computer = $script:computer; Gmsa = $null; Group = @(); InGroup = $false } -ScriptBlock {
                param ($Context, $Computer, $Gmsa, $Group, $InGroup)
                Mock -CommandName Get-Module -ParameterFilter { $ListAvailable } -MockWith { [pscustomobject]@{ Name = 'ActiveDirectory' } }
                Mock -CommandName Import-Module -ParameterFilter { $Name -eq 'ActiveDirectory' } -MockWith { }
                # The mock body sees the step's own variables, so the directory lives in the module's script scope.
                $script:testDirectory = @{ Computer = $Computer; Gmsa = $Gmsa; Group = $Group; InGroup = $InGroup }
                Mock -CommandName Search-SqlInstallDirectory -MockWith { $d = $script:testDirectory; if ($Filter -like '*objectCategory=computer*') { $d.Computer } elseif ($Filter -like '*msDS-GroupManagedServiceAccount*') { if ($d.Gmsa) { $d.Gmsa } } elseif ($Filter -like '*objectCategory=group*') { $d.Group } elseif ($Filter -like '*memberOf:1.2.840.113556.1.4.1941*' -and $d.InGroup) { $d.Computer } }
                Mock -CommandName New-ADServiceAccount -MockWith { }
                Mock -CommandName Start-Sleep -MockWith { }

                $result = Set-SqlStepGmsaAccount -Context $Context -Confirm:$false

                Should -Invoke -CommandName New-ADServiceAccount -Times 1 -Exactly -ParameterFilter {
                    $Name -eq 'sqldev01' -and $SamAccountName -eq 'sqldev01$' -and $DNSHostName -eq 'sqldev01.contoso.com' -and $Path -eq 'CN=Managed Service Accounts,DC=contoso,DC=com' -and @($PrincipalsAllowedToRetrieveManagedPassword) -contains 'CN=SQLN1,OU=Servers,DC=contoso,DC=com' -and $Server -eq 'contoso.com'
                }
                $result.Message | Should -BeLike '*created the gMSA sqldev01$*'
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

    Context 'ManagementStudio' {
        BeforeAll {
            $script:ssmsSettings = @{ installSsms = $true; ssmsPath = '\\fs\media\SSMS'; ssmsRequiredVersion = '22.13.2' }
            $script:ssms = {
                param ([string]$Version, [string]$Name = 'SQL Server Management Studio 22')
                [pscustomobject]@{ Name = $Name; Version = [version]$Version; Major = ([version]$Version).Major; InstallLocation = 'C:\Program Files\Microsoft SQL Server Management Studio 22\Release' }
            }
        }

        It 'Applies only when the definition installs SSMS' {
            Invoke-InSqlInstall -Parameters @{ With = (New-SqlInstallTestContext -Settings $script:ssmsSettings); Without = (New-SqlInstallTestContext) } -ScriptBlock {
                param ($With, $Without)
                Test-SqlStepManagementStudioApplicable -Context $With | Should -BeTrue
                Test-SqlStepManagementStudioApplicable -Context $Without | Should -BeFalse
            }
        }

        It 'Tests <Installed> against the required 22.13.2 as <Expected>' -ForEach @(
            @{ Installed = @(); Expected = $false }
            @{ Installed = @('22.12.1'); Expected = $false }
            @{ Installed = @('22.13.2'); Expected = $true }
            @{ Installed = @('22.14.0', '20.2.1'); Expected = $true }
        ) {
            $context = New-SqlInstallTestContext -Settings $script:ssmsSettings
            $entries = @(foreach ($version in $Installed) { & $script:ssms $version })
            Invoke-InSqlInstall -Parameters @{ Context = $context; Entries = $entries; Expected = $Expected } -ScriptBlock {
                param ($Context, $Entries, $Expected)
                Mock -CommandName Get-SqlStepManagementStudioInstalled -MockWith { $Entries }
                Test-SqlStepManagementStudio -Context $Context | Should -Be $Expected
            }
        }

        It 'Installs from the layout as SYSTEM without web access and asks for the restart of exit code 3010' {
            $context = New-SqlInstallTestContext -Settings $script:ssmsSettings
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Get-SqlStepManagementStudioProblem -MockWith { }
                Mock -CommandName Get-SqlStepManagementStudioLayout -MockWith { [pscustomobject]@{ Path = '\\fs\media\SSMS'; Version = [version]'22.13.2'; Problem = $null } }
                Mock -CommandName Get-SqlStepManagementStudioInstalled -MockWith { }
                Mock -CommandName Add-SqlStepManagementStudioCertificate -MockWith { $true }
                Mock -CommandName Invoke-SqlInstallSystemCommand -MockWith { 3010 }

                $result = Set-SqlStepManagementStudio -Context $Context
                $result.Message | Should -Be 'Installed SSMS 22.13.2. Added the certificate Microsoft Windows Code Signing PCA 2024.'
                $result.RebootRequired | Should -BeTrue
                Should -Invoke -CommandName Invoke-SqlInstallSystemCommand -Times 1 -Exactly -ParameterFilter {
                    $FilePath -eq '\\fs\media\SSMS\vs_SSMS.exe' -and $ArgumentList -eq '--noWeb --noUpdateInstaller --quiet --wait --norestart' -and $TimeoutMinutes -eq 60
                }
            }
        }

        It 'Updates an older SSMS 22 in its folder' {
            $context = New-SqlInstallTestContext -Settings $script:ssmsSettings
            Invoke-InSqlInstall -Parameters @{ Context = $context; Entry = (& $script:ssms '22.12.1') } -ScriptBlock {
                param ($Context, $Entry)
                Mock -CommandName Get-SqlStepManagementStudioProblem -MockWith { }
                Mock -CommandName Get-SqlStepManagementStudioLayout -MockWith { [pscustomobject]@{ Path = '\\fs\media\SSMS'; Version = [version]'22.13.2'; Problem = $null } }
                Mock -CommandName Get-SqlStepManagementStudioInstalled -MockWith { $Entry }
                Mock -CommandName Add-SqlStepManagementStudioCertificate -MockWith { $false }
                Mock -CommandName Invoke-SqlInstallSystemCommand -MockWith { 0 }

                $result = Set-SqlStepManagementStudio -Context $Context
                $result.Message | Should -Be 'Updated SSMS from 22.12.1 to 22.13.2.'
                $result.RebootRequired | Should -BeFalse
                Should -Invoke -CommandName Invoke-SqlInstallSystemCommand -Times 1 -Exactly -ParameterFilter {
                    $ArgumentList -eq 'update --noWeb --noUpdateInstaller --quiet --wait --norestart --installPath "C:\Program Files\Microsoft SQL Server Management Studio 22\Release"'
                }
            }
        }

        It 'Fails with the installer''s error lines' {
            $context = New-SqlInstallTestContext -Settings $script:ssmsSettings
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Get-SqlStepManagementStudioProblem -MockWith { }
                Mock -CommandName Get-SqlStepManagementStudioLayout -MockWith { [pscustomobject]@{ Path = '\\fs\media\SSMS'; Version = [version]'22.13.2'; Problem = $null } }
                Mock -CommandName Get-SqlStepManagementStudioInstalled -MockWith { }
                Mock -CommandName Add-SqlStepManagementStudioCertificate -MockWith { $false }
                Mock -CommandName Invoke-SqlInstallSystemCommand -MockWith { 5003 }
                Mock -CommandName Get-SqlStepManagementStudioInstallerError -MockWith { 'Signature verification failed.' }

                { Set-SqlStepManagementStudio -Context $Context } | Should -Throw 'The SSMS installer ended with exit code 5003 (signature or download error). Signature verification failed.'
            }
        }

        It 'Changes nothing when a problem stops the install' {
            $context = New-SqlInstallTestContext -Settings $script:ssmsSettings
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Get-SqlStepManagementStudioProblem -MockWith { 'The node does not trust the root certificate Microsoft Root Certificate Authority 2010.' }
                Mock -CommandName Invoke-SqlInstallSystemCommand -MockWith { 0 }

                { Set-SqlStepManagementStudio -Context $Context } | Should -Throw '*Microsoft Root Certificate Authority 2010*'
                Should -Invoke -CommandName Invoke-SqlInstallSystemCommand -Times 0 -Exactly
            }
        }

        It 'Finds <Case>' -ForEach @(
            @{ Case = 'no required version in the package'; Settings = @{ ssmsRequiredVersion = $null }; Layout = '22.13.2'; Root = @(); Message = '*names no required SSMS version*Software page*' }
            @{ Case = 'a layout older than required'; Settings = @{}; Layout = '22.12.1'; Root = @(); Message = '*holds version 22.12.1, older than the required 22.13.2*' }
            @{ Case = 'an untrusted root'; Settings = @{}; Layout = '22.13.2'; Root = @('Microsoft Root Certificate Authority 2011'); Message = '*does not trust the root certificate Microsoft Root Certificate Authority 2011*' }
        ) {
            # Variable names ignore case: $Settings is the test case, so the merge needs another name.
            $merged = $script:ssmsSettings.Clone()
            foreach ($key in $Settings.Keys) { $merged[$key] = $Settings[$key] }
            $context = New-SqlInstallTestContext -Settings $merged
            Invoke-InSqlInstall -Parameters @{ Context = $context; Layout = $Layout; Root = $Root; Message = $Message } -ScriptBlock {
                param ($Context, $Layout, $Root, $Message)
                Mock -CommandName Get-SqlStepManagementStudioLayout -MockWith { [pscustomobject]@{ Path = '\\fs\media\SSMS'; Version = [version]$Layout; Problem = $null } }
                Mock -CommandName Get-SqlStepManagementStudioMissingRoot -MockWith { $Root }
                Mock -CommandName Test-SqlStepManagementStudio -MockWith { $false }
                @(Get-SqlStepManagementStudioProblem -Context $Context) | Should -HaveCount 1
                (Get-SqlStepManagementStudioProblem -Context $Context) | Should -BeLike $Message
            }
        }

        It 'Finds nothing in the layout or the roots when the node already has the required SSMS' {
            $context = New-SqlInstallTestContext -Settings $script:ssmsSettings
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Get-SqlStepManagementStudioLayout -MockWith { [pscustomobject]@{ Path = '\\fs\media\SSMS'; Version = [version]'22.12.1'; Problem = $null } }
                Mock -CommandName Get-SqlStepManagementStudioMissingRoot -MockWith { 'Microsoft Root Certificate Authority 2011' }
                Mock -CommandName Test-SqlStepManagementStudio -MockWith { $true }
                @(Get-SqlStepManagementStudioProblem -Context $Context) | Should -HaveCount 0
                Should -Invoke -CommandName Get-SqlStepManagementStudioLayout -Times 0 -Exactly
                Should -Invoke -CommandName Get-SqlStepManagementStudioMissingRoot -Times 0 -Exactly
            }
        }

        It 'Reads the layout version from its channel manifest, or says what is missing' {
            $layout = Join-Path -Path $TestDrive -ChildPath 'ssms-layout'
            $null = New-Item -Path $layout -ItemType Directory -Force
            Set-Content -LiteralPath (Join-Path -Path $layout -ChildPath 'vs_SSMS.exe') -Value 'exe'
            Set-Content -LiteralPath (Join-Path -Path $layout -ChildPath 'ChannelManifest.json') -Value '{"info":{"productDisplayVersion":"22.13.2"}}'
            $good = New-SqlInstallTestContext -Settings @{ installSsms = $true; ssmsPath = $layout }
            $empty = New-SqlInstallTestContext -Settings @{ installSsms = $true; ssmsPath = (Join-Path -Path $TestDrive -ChildPath 'no-layout') }
            Invoke-InSqlInstall -Parameters @{ Good = $good; Empty = $empty } -ScriptBlock {
                param ($Good, $Empty)
                (Get-SqlStepManagementStudioLayout -Context $Good).Version | Should -Be ([version]'22.13.2')
                $Good.Cache['SsmsLayout'] | Should -Not -BeNullOrEmpty
                (Get-SqlStepManagementStudioLayout -Context $Empty).Problem | Should -BeLike '*has no vs_SSMS.exe*layout script from the Software page*'
            }
        }

        It 'Adds the intermediate certificate the package carries after checking its thumbprint' {
            $context = New-SqlInstallTestContext -Settings $script:ssmsSettings
            $context.PackageRoot = $script:templatePath
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Invoke-Command -RemoveParameterType Session -MockWith { $true }
                Add-SqlStepManagementStudioCertificate -Context $Context -Confirm:$false | Should -BeTrue
                Should -Invoke -CommandName Invoke-Command -Times 1 -Exactly -ParameterFilter { $ArgumentList[1] -eq 'D30F05F637E605239C0070D1EA9860D434AC2A94' }
            }
        }

        It 'Reports <Case>' -ForEach @(
            @{ Case = 'a node without SSMS'; Installed = @(); Required = '22.13.2'; Text = 'No SSMS on the node.'; Attention = $false }
            @{ Case = 'the required version'; Installed = @('22.13.2'); Required = '22.13.2'; Text = 'SSMS 22.13.2, required 22.13.2.'; Attention = $false }
            @{ Case = 'an older SSMS 22'; Installed = @('22.12.1'); Required = '22.13.2'; Text = 'SSMS 22.12.1, older than the required 22.13.2.'; Attention = $true }
            @{ Case = 'an SSMS out of support'; Installed = @('22.13.2', '20.2.1'); Required = '22.13.2'; Text = 'SSMS 22.13.2, required 22.13.2; SSMS 20.2.1, out of support.'; Attention = $true }
            @{ Case = 'a package without a required version'; Installed = @('22.12.1'); Required = $null; Text = 'SSMS 22.12.1, no required version in the package.'; Attention = $false }
        ) {
            $context = New-SqlInstallTestContext -Settings @{ ssmsRequiredVersion = $Required }
            $entries = @(foreach ($version in $Installed) { & $script:ssms $version })
            Invoke-InSqlInstall -Parameters @{ Context = $context; Entries = $entries; Text = $Text; Attention = $Attention } -ScriptBlock {
                param ($Context, $Entries, $Text, $Attention)
                Mock -CommandName Get-SqlStepManagementStudioInstalled -MockWith { $Entries }
                $report = Get-SqlStepManagementStudioReport -Context $Context
                $report.Text | Should -Be $Text
                $report.Attention | Should -Be $Attention
            }
        }

        It 'Reports <Case> of a definition that installs SSMS' -ForEach @(
            @{ Case = 'an old layout share'; Layout = [pscustomobject]@{ Path = '\\fs\media\SSMS'; Version = [version]'22.12.1'; Problem = $null }; Text = 'SSMS 22.13.2, required 22.13.2; The SSMS layout \\fs\media\SSMS holds version 22.12.1, older than the required 22.13.2; refresh it with the layout script from the Software page of the SQL Install Wizard.'; Attention = $true }
            @{ Case = 'a current layout share'; Layout = [pscustomobject]@{ Path = '\\fs\media\SSMS'; Version = [version]'22.13.2'; Problem = $null }; Text = 'SSMS 22.13.2, required 22.13.2.'; Attention = $false }
            @{ Case = 'an unreadable layout share'; Layout = [pscustomobject]@{ Path = '\\fs\media\SSMS'; Version = $null; Problem = 'The SSMS layout \\fs\media\SSMS has no vs_SSMS.exe.' }; Text = 'SSMS 22.13.2, required 22.13.2; The SSMS layout \\fs\media\SSMS has no vs_SSMS.exe.'; Attention = $true }
        ) {
            $context = New-SqlInstallTestContext -Settings $script:ssmsSettings
            $entries = @(& $script:ssms '22.13.2')
            Invoke-InSqlInstall -Parameters @{ Context = $context; Entries = $entries; Layout = $Layout; Text = $Text; Attention = $Attention } -ScriptBlock {
                param ($Context, $Entries, $Layout, $Text, $Attention)
                Mock -CommandName Get-SqlStepManagementStudioInstalled -MockWith { $Entries }
                Mock -CommandName Get-SqlStepManagementStudioLayout -MockWith { $Layout }
                $report = Get-SqlStepManagementStudioReport -Context $Context
                $report.Text | Should -Be $Text
                $report.Attention | Should -Be $Attention
            }
        }

        It 'Runs a program as SYSTEM and returns <Answer> as <Expected>' -ForEach @(
            @{ Answer = '3010'; Expected = 'exit code 3010' }
            @{ Answer = 'Timeout'; Expected = 'a timeout' }
            @{ Answer = 'Error: The network path was not found.'; Expected = 'a start failure' }
        ) {
            $context = New-SqlInstallTestContext
            Invoke-InSqlInstall -Parameters @{ Context = $context; Answer = $Answer } -ScriptBlock {
                param ($Context, $Answer)
                Mock -CommandName Invoke-Command -RemoveParameterType Session -MockWith { $Answer }
                $run = { Invoke-SqlInstallSystemCommand -Context $Context -Name 'Ssms' -FilePath '\\fs\media\SSMS\vs_SSMS.exe' -ArgumentList '--quiet' -TimeoutMinutes 5 }
                switch ($Answer) {
                    '3010' { & $run | Should -Be 3010 }
                    'Timeout' { $run | Should -Throw '*did not finish within 5 minutes on SQLN1*' }
                    default { $run | Should -Throw '*could not be started on SQLN1: Error: The network path was not found.*' }
                }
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

        It 'Installs from the archive the package carries' {
            $packageRoot = Join-Path -Path $TestDrive -ChildPath 'package'
            $null = New-Item -Path (Join-Path -Path $packageRoot -ChildPath 'Tools') -ItemType Directory -Force
            Set-Content -LiteralPath (Join-Path -Path $packageRoot -ChildPath 'Tools\FirstResponderKit.zip') -Value 'zip'
            $context = New-SqlInstallTestContext -Settings @{ optionalTools = @('FirstResponderKit') }
            $context.PackageRoot = $packageRoot
            Invoke-InSqlInstall -Parameters @{ Context = $context; Expected = (Join-Path -Path $packageRoot -ChildPath 'Tools\FirstResponderKit.zip') } -ScriptBlock {
                param ($Context, $Expected)
                Mock -CommandName Connect-SqlInstallInstance -MockWith { 'connection' }
                Mock -CommandName Invoke-DbaQuery -MockWith { [System.DBNull]::Value }
                Mock -CommandName Install-DbaFirstResponderKit -MockWith { }
                Mock -CommandName Test-SqlStepOptionalToolGitHub -MockWith { throw 'GitHub must not be asked when the package carries the archive.' }

                (Set-SqlStepOptionalTool -Context $Context).Message | Should -Be 'Installed FirstResponderKit.'
                Should -Invoke -CommandName Install-DbaFirstResponderKit -Times 1 -Exactly -ParameterFilter { $LocalFile -eq $Expected }
            }
        }

        It 'Finds no source for <Case>' -ForEach @(
            @{ Case = 'a package without the archive, GitHub, or a cached copy'; Settings = @{ optionalTools = @('WhoIsActive') }; GitHub = $false; Message = 'The package has no archive of WhoIsActive, and the run host cannot reach github.com*generate the package again*' }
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
