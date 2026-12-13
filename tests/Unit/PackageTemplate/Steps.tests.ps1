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
                Test-SqlStepPrerequisite -Context $Context | Should -BeFalse
                { Set-SqlStepPrerequisite -Context $Context } | Should -Throw $Message
            }
        }

        It 'Asks for a restart when only a restart is pending' {
            $context = New-SqlInstallTestContext
            Invoke-InSqlInstall -Parameters @{ Context = $context; Info = (& $script:nodeInfo -PendingReboot $true) } -ScriptBlock {
                param ($Context, $Info)
                Mock -CommandName Get-SqlInstallNodeInfo -MockWith { $Info }
                (Set-SqlStepPrerequisite -Context $Context).RebootRequired | Should -BeTrue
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
        It 'Installs with the settings, the gMSA without password, and TempDB files from the real cores' {
            $secrets = [pscustomobject]@{ Engine = [pscredential]::new('CONTOSO\sqldev01$', [securestring]::new()); Agent = $null; Sa = $null; ProductKey = $null }
            $context = New-SqlInstallTestContext -Settings @{ instanceName = 'PAYROLL'; features = @('Engine', 'FullText') } -Secrets $secrets
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Get-SqlInstallNodeInfo -MockWith { [pscustomobject]@{ LogicalProcessors = 16 } }
                Mock -CommandName Install-DbaInstance -MockWith { [pscustomobject]@{ Successful = $true; ExitCode = 0; Notes = @() } }

                $result = Set-SqlStepInstance -Context $Context

                $result.RebootRequired | Should -BeFalse
                Should -Invoke -CommandName Install-DbaInstance -Times 1 -Exactly -ParameterFilter {
                    $SqlInstance -eq 'SQLN1' -and $InstanceName -eq 'PAYROLL' -and $Version -eq '2022' -and
                    ($Feature -join ',') -eq 'Engine,FullText' -and $Path -eq 'C:\SqlInstallWizard\Media\SQL2022\Setup' -and
                    $Port -eq 14330 -and $Authentication -eq 'Default' -and ($AdminAccount -join ',') -eq 'CONTOSO\SQL-Admins' -and
                    $Configuration.SQLTEMPDBFILECOUNT -eq 8 -and $ProductID -eq '22222-00000-00000-00000-00000' -and
                    $EngineCredential.UserName -eq 'CONTOSO\sqldev01$' -and $EngineCredential.Password.Length -eq 0 -and
                    -not $PesterBoundParameters.ContainsKey('UpdateSourcePath') -and -not $PesterBoundParameters.ContainsKey('SaCredential')
                }
            }
        }

        It 'Keeps an explicit TempDB file count and passes the product key secret' {
            $secrets = [pscustomobject]@{ Engine = $null; Agent = $null; Sa = $null; ProductKey = [System.Net.NetworkCredential]::new('', 'AAAAA-BBBBB').SecurePassword }
            $context = New-SqlInstallTestContext -Settings @{ edition = 'Standard'; tempDbFileCount = 4 } -Origin @{ tempDbFileCount = 'Definition' } -Secrets $secrets
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Get-SqlInstallNodeInfo -MockWith { throw 'not expected' }
                Mock -CommandName Install-DbaInstance -MockWith { [pscustomobject]@{ Successful = $true; ExitCode = 3010; Notes = @() } }

                (Set-SqlStepInstance -Context $Context).RebootRequired | Should -BeTrue
                Should -Invoke -CommandName Install-DbaInstance -Times 1 -Exactly -ParameterFilter { $Configuration.SQLTEMPDBFILECOUNT -eq 4 -and $ProductID -eq 'AAAAA-BBBBB' }
            }
        }

        It 'Stops with the setup exit code when the install fails' {
            $context = New-SqlInstallTestContext
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Get-SqlInstallNodeInfo -MockWith { [pscustomobject]@{ LogicalProcessors = 4 } }
                Mock -CommandName Install-DbaInstance -MockWith { [pscustomobject]@{ Successful = $false; ExitCode = -2068643839; Notes = @('Setup failed.'); LogFile = 'C:\Summary.txt' } }

                { Set-SqlStepInstance -Context $Context } | Should -Throw '*exit code -2068643839*Setup failed.*C:\Summary.txt*'
            }
        }
    }

    Context 'Network' {
        It 'Sets the port, asks for a service restart, and creates the firewall rule' {
            $context = New-SqlInstallTestContext
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Get-SqlInstallTcpPort -MockWith { [pscustomobject]@{ TcpPort = ''; TcpDynamicPorts = '0' } }
                Mock -CommandName Get-DbaFirewallRule -MockWith { }
                Mock -CommandName Set-DbaTcpPort -MockWith { }
                Mock -CommandName New-DbaFirewallRule -MockWith { }

                Test-SqlStepNetwork -Context $Context | Should -BeFalse
                (Set-SqlStepNetwork -Context $Context).RestartSqlService | Should -BeTrue
                Should -Invoke -CommandName Set-DbaTcpPort -Times 1 -Exactly -ParameterFilter { $SqlInstance -eq 'SQLN1' -and $Port -eq 14330 }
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

                $result = Set-SqlStepSpn -Context $Context

                $result.Status | Should -Be 'Warning'
                $result.Message | Should -BeLike '*setspn -S MSSQLSvc/SQLN1.contoso.com:14330 CONTOSO\sqldev01$*'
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
                Mock -CommandName Test-DbaMaxMemory -MockWith { [pscustomobject]@{ RecommendedValue = 25600 } }
                Mock -CommandName Test-DbaMaxDop -MockWith { [pscustomobject]@{ RecommendedMaxDop = 4 } }
                Mock -CommandName Get-DbaSpConfigure -MockWith { $Configured }
                Mock -CommandName Set-DbaMaxMemory -MockWith { }
                Mock -CommandName Set-DbaMaxDop -MockWith { }

                Test-SqlStepResourceSetting -Context $Context | Should -BeFalse
                $null = Set-SqlStepResourceSetting -Context $Context

                Should -Invoke -CommandName Set-DbaMaxMemory -Times 1 -Exactly -ParameterFilter { $Max -eq 25600 -and $SqlInstance -eq 'SQLN1,14330' }
                Should -Invoke -CommandName Set-DbaMaxDop -Times 0 -Exactly
            }
        }

        It 'Keeps explicit values and caps Express at 1410 MB' {
            $context = New-SqlInstallTestContext -Settings @{ edition = 'Express'; maxMemoryMB = 4096; maxDop = 2; costThreshold = 50 } -Origin @{ maxMemoryMB = 'Definition'; maxDop = 'Definition' }
            Invoke-InSqlInstall -Parameters @{ Context = $context; Configured = (& $script:configured -Memory 1410 -MaxDop 2 -Cost 50) } -ScriptBlock {
                param ($Context, $Configured)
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
                Mock -CommandName Invoke-DbaQuery -ParameterFilter { $SqlParameter.Name -eq 'dbo.CommandExecute' } -MockWith { 1234 }
                Mock -CommandName Invoke-DbaQuery -ParameterFilter { $SqlParameter.Name -eq 'dbo.sp_WhoIsActive' } -MockWith { [System.DBNull]::Value }
                Mock -CommandName Install-DbaMaintenanceSolution -MockWith { }
                Mock -CommandName Install-DbaWhoIsActive -MockWith { }

                Test-SqlStepOptionalTool -Context $Context | Should -BeFalse
                (Set-SqlStepOptionalTool -Context $Context).Message | Should -Be 'Installed WhoIsActive.'
                Should -Invoke -CommandName Install-DbaWhoIsActive -Times 1 -Exactly -ParameterFilter { $Database -eq 'master' }
                Should -Invoke -CommandName Install-DbaMaintenanceSolution -Times 0 -Exactly
            }
        }
    }

    Context 'TlsCertificate and ErrorLog' {
        It 'Do not apply without a thumbprint or an error log count' {
            $context = New-SqlInstallTestContext
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Test-SqlStepTlsCertificateApplicable -Context $Context | Should -BeFalse
                Test-SqlStepErrorLogApplicable -Context $Context | Should -BeFalse
            }
        }

        It 'Binds the certificate and asks for a service restart' {
            $context = New-SqlInstallTestContext -Settings @{ tlsThumbprint = 'ABCDEF0123456789ABCDEF0123456789ABCDEF01' }
            Invoke-InSqlInstall -Parameters @{ Context = $context } -ScriptBlock {
                param ($Context)
                Mock -CommandName Get-DbaNetworkCertificate -MockWith { [pscustomobject]@{ Thumbprint = $null } }
                Mock -CommandName Set-DbaNetworkCertificate -MockWith { }

                Test-SqlStepTlsCertificate -Context $Context | Should -BeFalse
                (Set-SqlStepTlsCertificate -Context $Context).RestartSqlService | Should -BeTrue
                Should -Invoke -CommandName Set-DbaNetworkCertificate -Times 1 -Exactly -ParameterFilter { $Thumbprint -eq 'ABCDEF0123456789ABCDEF0123456789ABCDEF01' }
            }
        }
    }
}
