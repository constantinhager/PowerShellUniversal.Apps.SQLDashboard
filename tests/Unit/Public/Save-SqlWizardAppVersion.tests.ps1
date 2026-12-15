BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The bundled native SQLite library is the Windows x64 build.
Describe 'Save-SqlWizardAppVersion' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-version.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath

        function Set-TestDraft {
            param ($Context, $Version, [hashtable]$Extra)
            InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Context = $Context; Version = $Version; Extra = $Extra } -ScriptBlock {
                param ($Context, $Version, $Extra)
                $document = @{ topology = $Version.Topology; sqlVersion = $Version.SqlVersion; answers = $Version.Answers + $Extra; nodes = @($Version.Nodes | ForEach-Object -Process { @{ ComputerName = $_.ComputerName; MemoryGB = $_.MemoryGB; LogicalCores = $_.LogicalCores; Volumes = @($_.Volumes) } }) }
                Set-SqlWizardDefinitionDraft -Context $Context -DefinitionId $Version.DefinitionId -CurrentStep 10 -Answers $document -Confirm:$false
            }
        }
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    BeforeEach {
        $script:version = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name "SQL-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
    }

    It 'Saves a changed draft as the next version and removes the draft' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        Set-TestDraft -Context $script:data.ContosoAuthor -Version $script:version -Extra @{ maxDop = 4 }

        $saved = Save-SqlWizardAppVersion -DefinitionId $script:version.DefinitionId -Confirm:$false

        $saved.Version | Should -Be 2
        $saved.Answers['maxDop'] | Should -Be 4
        (Get-SqlWizardAppDraft -DefinitionId $script:version.DefinitionId).Source | Should -Be 'Version'
    }

    It 'Refuses to save when nothing changed since the latest version' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')

        { Save-SqlWizardAppVersion -DefinitionId $script:version.DefinitionId -Confirm:$false } | Should -Throw -ExceptionType ([System.InvalidOperationException])
    }

    It 'Refuses an invalid draft with its validation errors' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        Set-TestDraft -Context $script:data.ContosoAuthor -Version $script:version -Extra @{ maxDop = 500 }

        { Save-SqlWizardAppVersion -DefinitionId $script:version.DefinitionId -Confirm:$false } | Should -Throw -ExceptionType ([System.ArgumentException])
    }

    It 'Refuses a reader' {
        $User = 'bob'
        $Roles = @('SqlWizard-User', 'Contoso-Reader')

        { Save-SqlWizardAppVersion -DefinitionId $script:version.DefinitionId -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
    }
}
