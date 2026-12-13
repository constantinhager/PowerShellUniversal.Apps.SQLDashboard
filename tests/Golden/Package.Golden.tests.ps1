BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\Unit\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# Generates the package of a fixed definition with an empty template and
# compares it with the committed files in Standalone/. When a deliberate
# format change breaks this test, review the diff of the extracted files and
# replace the files in Standalone/ with them.
Describe 'Golden package' -Tag 'Golden' -Skip:(-not $IsWindows) {
    BeforeAll {
        $data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'golden.db')
        $template = Join-Path -Path $TestDrive -ChildPath 'empty-template'
        $null = New-Item -Path $template -ItemType Directory

        $script:package = InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $data.ContosoAuthor; CustomerId = $data.ContosoId; OutputPath = (Join-Path -Path $TestDrive -ChildPath 'packages'); TemplatePath = $template } -ScriptBlock {
            param ($Context, $CustomerId, $OutputPath, $TemplatePath)

            $definition = New-SqlWizardDefinition -Context $Context -CustomerId $CustomerId -Name 'Golden-Standalone' -Owner 'DBA team'
            $version = Save-SqlWizardDefinitionVersion -Context $Context -DefinitionId $definition.Id -Topology 'Standalone' -SqlVersion '2022' -Answers @{
                domain             = 'contoso.com'
                edition            = 'Standard'
                mediaPath          = '\\fileserver\media\SQL2022'
                features           = @('Engine', 'FullText')
                instanceName       = 'PAYROLL'
                collation          = 'Latin1_General_CI_AS'
                engineAccount      = @{ type = 'Gmsa'; name = 'CONTOSO\sqlpay01$' }
                agentAccount       = @{ type = 'DomainUser'; name = 'CONTOSO\svc-sqlagent'; secretName = 'SqlAgentPassword' }
                authenticationMode = 'Mixed'
                saSecretName       = 'SqlSaPassword'
                sysadminGroups     = @('CONTOSO\SQL-Admins', 'CONTOSO\Payroll-DBA')
                dataPath           = 'D:\MSSQL\Data'
                logPath            = 'L:\MSSQL\Log'
                tempDbPath         = 'T:\MSSQL\TempDB'
                backupPath         = 'D:\MSSQL\Backup'
                tcpPort            = 14330
                openFirewall       = $true
                costThreshold      = 50
            } -Node @(
                @{ ComputerName = 'SQLPAY01'; MemoryGB = 64; LogicalCores = 16; Volumes = @(@{ Letter = 'D'; SizeGB = 500 }, @{ Letter = 'L'; SizeGB = 100 }, @{ Letter = 'T'; SizeGB = 50 }) }
                @{ ComputerName = 'SQLPAY02'; MemoryGB = 12; LogicalCores = 4; Volumes = @(@{ Letter = 'D'; SizeGB = 200 }, @{ Letter = 'L'; SizeGB = 50 }, @{ Letter = 'T'; SizeGB = 20 }) }
            )

            New-SqlWizardPackage -Context $Context -DefinitionVersionId $version.Id -OutputPath $OutputPath -TemplatePath $TemplatePath
        }

        $script:extracted = Join-Path -Path $TestDrive -ChildPath 'extracted'
        Expand-Archive -LiteralPath $script:package.FilePath -DestinationPath $script:extracted
        $script:goldenPath = Join-Path -Path $PSScriptRoot -ChildPath 'Standalone'
    }

    It 'Has the same files as the committed golden package' {
        $read = {
            param ($Root)
            Get-ChildItem -LiteralPath $Root -Recurse -File |
                ForEach-Object -Process { $_.FullName.Substring($Root.Length + 1).Replace('\', '/') } |
                Where-Object -FilterScript { $_ -cne 'manifest.json' } |
                Sort-Object
        }

        & $read $script:extracted | Should -Be @(& $read $script:goldenPath)
    }

    It 'Has the same content as the committed golden package, file by file' {
        foreach ($file in Get-ChildItem -LiteralPath $script:goldenPath -Recurse -File) {
            $relativePath = $file.FullName.Substring($script:goldenPath.Length + 1)
            $actual = [System.IO.File]::ReadAllText((Join-Path -Path $script:extracted -ChildPath $relativePath))
            $actual | Should -BeExactly ([System.IO.File]::ReadAllText($file.FullName)) -Because "$relativePath must match the golden file"
        }
    }

    It 'Has the content hash of the committed golden package' {
        $expected = InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $script:goldenPath } -ScriptBlock {
            param ($Path)
            (Get-SqlWizardContentHash -Path $Path).ContentHash
        }

        $script:package.ContentHash | Should -BeExactly $expected
    }
}
