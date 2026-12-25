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
Describe 'Remove-SqlWizardAppProfileOverride' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'profile-override.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    BeforeEach {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        $script:definition = New-SqlWizardAppDefinition -CustomerId $script:data.ContosoId -Name "SQL-$([guid]::NewGuid().ToString('N').Substring(0, 8))" -Confirm:$false
    }

    It 'Removes the own values that the chosen profile overrides and keeps the rest of the draft' {
        $prodId = InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $layer = @(Get-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId)[0]
            if (-not $layer) {
                $layer = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            }
            (New-SqlWizardProfile -Context $Data.Admin -LayerId $layer.Id -Name "P$([guid]::NewGuid().ToString('N').Substring(0, 6))" -Settings @{ tcpPort = 5000; installSsms = $true } -Confirm:$false).Id
        }
        # Own values saved before the profile is chosen.
        $null = Save-SqlWizardAppDraft -DefinitionId $script:definition.Id -Step 6 -Value @{ tcpPort = '1433'; openFirewall = $true } -Confirm:$false
        $null = Save-SqlWizardAppDraft -DefinitionId $script:definition.Id -Step 1 -Value @{ topology = 'Standalone'; domain = 'contoso.com'; nodes = @(@{ ComputerName = 'SQL01' }); profiles = @($prodId) } -CurrentStep 1 -Confirm:$false
        $state = Get-SqlWizardAppDraft -DefinitionId $script:definition.Id
        $state.Answers['tcpPort'] | Should -Be 1433
        $state.AppliedAnswers['tcpPort'] | Should -Be 5000
        @($state.ProfileAnswers | Where-Object -Property Overridden).Name | Should -Be @('tcpPort')

        $removed = Remove-SqlWizardAppProfileOverride -DefinitionId $script:definition.Id -Confirm:$false

        $removed | Should -Be @('tcpPort')
        $state = Get-SqlWizardAppDraft -DefinitionId $script:definition.Id
        $state.Answers.ContainsKey('tcpPort') | Should -BeFalse
        $state.Answers['openFirewall'] | Should -BeTrue
        $state.ProfileIds | Should -Be @($prodId)
        $state.CurrentStep | Should -Be 1
        Remove-SqlWizardAppProfileOverride -DefinitionId $script:definition.Id -Confirm:$false | Should -BeNullOrEmpty
    }

    It 'Refuses a Reader of the customer' {
        $User = 'bob'
        $Roles = @('SqlWizard-User', 'Contoso-Reader')

        { Remove-SqlWizardAppProfileOverride -DefinitionId $script:definition.Id -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
    }
}
