BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath 'SqlWizardTestHelper.ps1')

    # PowerShell Universal is not installed on build agents; stub its role commands so they can be mocked.
    $script:stubbedCommands = foreach ($commandName in 'New-PSURole', 'Get-PSURole', 'Remove-PSURole') {
        if (-not (Get-Command -Name $commandName -ErrorAction SilentlyContinue)) {
            $null = New-Item -Path "Function:\global:$commandName" -Value {
                [CmdletBinding()]
                param ($Name, $Description, $ClaimType, $ClaimValue, $Id)
                throw 'Not mocked.'
            }
            $commandName
        }
    }

    # Every table of the database; a refused call must leave all of them unchanged.
    $script:tables = 'Customer', 'CustomerRole', 'InstallDefinition', 'DefinitionDraft', 'DefinitionVersion', 'Node', 'Package', 'SqlVersion', 'ProfileLayer', 'Profile', 'DefinitionProfile', 'OwnerTeam', 'PrerequisiteRequest', 'RequestEvent', 'SigningKey', 'CheckResult', 'VerificationRun', 'InventoryUpload', 'NodeInventory'
    $script:getState = {
        $state = [ordered]@{}
        foreach ($table in $script:tables) {
            $state[$table] = Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table $table
        }
        $state['PackageFiles'] = @(Get-ChildItem -Path $script:packagePath -File -Recurse -ErrorAction SilentlyContinue).Count
        $state['Deactivated'] = @(InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $script:data.Admin } -ScriptBlock {
                param ($Context)
                Get-SqlWizardCustomer -Context $Context -IncludeDeactivated | Where-Object -Property Status -EQ 'Deactivated'
            }).Count
        # Profile names and settings, so a rename or a changed setting shows too.
        $state['Profiles'] = InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $script:data.Admin } -ScriptBlock {
            param ($Context)
            @(Get-SqlWizardProfileLayer -Context $Context | ForEach-Object -Process { "$($_.Name)@$($_.Position)"; foreach ($profileItem in $_.Profiles) { "$($profileItem.Name)=$($profileItem.Settings | ConvertTo-Json -Compress)" } }) -join ';'
        }
        $state['Baseline'] = InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $script:data.Admin } -ScriptBlock {
            param ($Context)
            (Get-SqlWizardBaselineProfile -Context $Context).Settings | ConvertTo-Json -Compress
        }
        # As JSON, so two states compare as one string.
        $state | ConvertTo-Json -Compress
    }
}

AfterAll {
    foreach ($commandName in $script:stubbedCommands) {
        Remove-Item -Path "Function:\global:$commandName" -ErrorAction SilentlyContinue
    }
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# WP6 acceptance: a Reader cannot save, and a member of one customer sees nothing of another.
# The cases go through the exported app commands the pages call, with the user from $User and $Roles.
# The bundled native SQLite library is the Windows x64 build.
Describe 'Customer isolation of the app commands' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:originalOutput = Get-PSFConfigValue -FullName 'SqlInstallWizard.Package.OutputPath'
        $script:packagePath = Join-Path -Path $TestDrive -ChildPath 'packages'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-isolation.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
        Set-PSFConfig -FullName 'SqlInstallWizard.Package.OutputPath' -Value $script:packagePath

        # Contoso holds a definition with version 1, a package of it, and a changed draft that an author could save.
        $script:version = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'SQL-Contoso'
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        $null = New-SqlWizardAppPackage -DefinitionId $script:version.DefinitionId -Confirm:$false
        $null = Save-SqlWizardAppDraft -DefinitionId $script:version.DefinitionId -Step 8 -Value @{ maxDop = '2' } -CurrentStep 8 -Confirm:$false
        # Contoso also holds the layer Environment with the profile Prod and the empty layer Spare, which only an Administrator or Contoso's Admin role may change.
        $User = 'admin'
        $Roles = @('Administrator')
        $layerId = (New-SqlWizardAppProfileLayer -CustomerId $script:data.ContosoId -Name 'Environment' -Confirm:$false).Id
        $emptyLayerId = (New-SqlWizardAppProfileLayer -CustomerId $script:data.ContosoId -Name 'Spare' -Confirm:$false).Id
        $profileId = (New-SqlWizardAppProfile -LayerId $layerId -Name 'Prod' -Confirm:$false).Id
        $teamId = (New-SqlWizardAppOwnerTeam -CustomerId $script:data.ContosoId -Name 'AD' -Confirm:$false).Id
        # An open request of Contoso's AD team (WP15), which only Contoso's roles and the team see.
        $requestId = New-SqlWizardTestRequest -Context $script:data.Admin -CustomerId $script:data.ContosoId -OwnerTeamId $teamId -Status 'Sent'
        # Prod sets the manual channel and owns a signing key (WP16), which only Contoso's Admin role changes.
        $keyId = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; ProfileId = $profileId } -ScriptBlock {
            param ($Data, $ProfileId)
            $null = Set-SqlWizardProfile -Context $Data.Admin -Id $ProfileId -VerificationChannel Manual -Confirm:$false
            (New-SqlWizardSigningKey -Context $Data.Admin -ProfileId $ProfileId -StoreSecret { } -Confirm:$false).KeyId
        }

        $script:ids = @{
            CustomerId   = $script:data.ContosoId
            DefinitionId = $script:version.DefinitionId
            ProfileId    = $profileId
            LayerId      = $layerId
            EmptyLayerId = $emptyLayerId
            TeamId       = $teamId
            RequestId    = $requestId
            KeyId        = $keyId
        }
        $script:unknownIds = @{
            RequestId    = [guid]::NewGuid().ToString()
            KeyId        = 'k-000000'
            CustomerId   = [guid]::NewGuid().ToString()
            DefinitionId = [guid]::NewGuid().ToString()
            ProfileId    = [guid]::NewGuid().ToString()
            LayerId      = [guid]::NewGuid().ToString()
            EmptyLayerId = [guid]::NewGuid().ToString()
            TeamId       = [guid]::NewGuid().ToString()
        }

        # Commands on the prerequisite requests of a customer (WP15): only its roles and its owner teams see them.
        $script:requestCommands = [ordered]@{
            'Get-SqlWizardAppRequestCustomer'          = { param ($Ids) Get-SqlWizardAppRequestCustomer }
            'Get-SqlWizardAppPrerequisiteRequest'      = { param ($Ids) Get-SqlWizardAppPrerequisiteRequest -CustomerId $Ids.CustomerId }
            'Complete-SqlWizardAppPrerequisiteRequest' = { param ($Ids) Complete-SqlWizardAppPrerequisiteRequest -Id $Ids.RequestId -Confirm:$false }
            'Get-SqlWizardAppRequestScript'            = { param ($Ids) Get-SqlWizardAppRequestScript -Id $Ids.RequestId }
        }

        # Commands that change a customer's profiles: they need the customer's Admin role (plan P30).
        $script:profileCommands = [ordered]@{
            'New-SqlWizardAppProfile'        = { param ($Ids) New-SqlWizardAppProfile -LayerId $Ids.LayerId -Name 'Intruder' -Confirm:$false }
            'Set-SqlWizardAppProfile'        = { param ($Ids) Set-SqlWizardAppProfile -Id $Ids.ProfileId -Name 'Renamed' -Confirm:$false }
            'Set-SqlWizardAppProfileSetting' = { param ($Ids) Set-SqlWizardAppProfileSetting -Kind Profile -Id $Ids.ProfileId -Name 'maxDop' -Value '4' -Confirm:$false }
            'New-SqlWizardAppProfileLayer'    = { param ($Ids) New-SqlWizardAppProfileLayer -CustomerId $Ids.CustomerId -Name 'Intruder' -Confirm:$false }
            'Set-SqlWizardAppProfileLayer'    = { param ($Ids) Set-SqlWizardAppProfileLayer -Id $Ids.LayerId -Move Down -Confirm:$false }
            'Remove-SqlWizardAppProfileLayer' = { param ($Ids) Remove-SqlWizardAppProfileLayer -Id $Ids.EmptyLayerId -Confirm:$false }
            'Remove-SqlWizardAppProfile'      = { param ($Ids) Remove-SqlWizardAppProfile -Id $Ids.ProfileId -Confirm:$false }
            'New-SqlWizardAppOwnerTeam'       = { param ($Ids) New-SqlWizardAppOwnerTeam -CustomerId $Ids.CustomerId -Name 'Intruder' -Confirm:$false }
            'Rename-SqlWizardAppOwnerTeam'    = { param ($Ids) Rename-SqlWizardAppOwnerTeam -Id $Ids.TeamId -Name 'Intruder' -Confirm:$false }
            'Remove-SqlWizardAppOwnerTeam'    = { param ($Ids) Remove-SqlWizardAppOwnerTeam -Id $Ids.TeamId -Confirm:$false }
            'Set-SqlWizardAppOwnerTeamGroup'  = { param ($Ids) Set-SqlWizardAppOwnerTeamGroup -Id $Ids.TeamId -IdentityGroup 'BUILTIN\Users' -Confirm:$false }
            'New-SqlWizardAppSigningKey'      = { param ($Ids) New-SqlWizardAppSigningKey -ProfileId $Ids.ProfileId -Rotate -Confirm:$false }
            'Revoke-SqlWizardAppSigningKey'   = { param ($Ids) Revoke-SqlWizardAppSigningKey -KeyId $Ids.KeyId -Confirm:$false }
            'Test-SqlWizardAppDirectChannel'  = { param ($Ids) Test-SqlWizardAppDirectChannel -ProfileId $Ids.ProfileId }
        }

        # Commands on a customer's software (WP17, plan P57): only the editor of its software changes it,
        # and a user without a role for the customer gets the error of an unknown customer.
        $script:softwareCommands = [ordered]@{
            'Set-SqlWizardAppSsmsLayout'       = { param ($Ids) Set-SqlWizardAppSsmsLayout -CustomerId $Ids.CustomerId -Path '\\fs\media\SSMS' -Confirm:$false }
            'Get-SqlWizardAppSsmsLayoutScript' = { param ($Ids) Get-SqlWizardAppSsmsLayoutScript -CustomerId $Ids.CustomerId }
            'Set-SqlWizardAppSsmsVersion'      = { param ($Ids) Set-SqlWizardAppSsmsVersion -CustomerId $Ids.CustomerId -Version '22.14.0' -Confirm:$false }
            'Save-SqlWizardAppToolArchive'     = { param ($Ids) Save-SqlWizardAppToolArchive -CustomerId $Ids.CustomerId -Name 'WhoIsActive' -Path 'TestDrive:\none.zip' -Confirm:$false }
            'Remove-SqlWizardAppToolArchive'   = { param ($Ids) Remove-SqlWizardAppToolArchive -CustomerId $Ids.CustomerId -Name 'WhoIsActive' -Confirm:$false }
            'Get-SqlWizardAppToolArchive'      = { param ($Ids) Get-SqlWizardAppToolArchive -CustomerId $Ids.CustomerId }
        }

        # Commands that read or change customer data, with a call that takes the IDs to use.
        $script:readCommands = [ordered]@{
            'Get-SqlWizardAppDraft'   = { param ($Ids) Get-SqlWizardAppDraft -DefinitionId $Ids.DefinitionId }
            'Get-SqlWizardAppReview'  = { param ($Ids) Get-SqlWizardAppReview -DefinitionId $Ids.DefinitionId }
            'Get-SqlWizardAppVerification'    = { param ($Ids) Get-SqlWizardAppVerification -DefinitionId $Ids.DefinitionId }
            'Invoke-SqlWizardAppVerification' = { param ($Ids) Invoke-SqlWizardAppVerification -DefinitionId $Ids.DefinitionId }
            'Get-SqlWizardAppStepChoice' = { param ($Ids) Get-SqlWizardAppStepChoice -DefinitionId $Ids.DefinitionId }
            'Get-SqlWizardAppPackage' = { param ($Ids) Get-SqlWizardAppPackage -DefinitionId $Ids.DefinitionId -IncludeContent }
        }
        $script:writeCommands = [ordered]@{
            'New-SqlWizardAppDefinition' = { param ($Ids) New-SqlWizardAppDefinition -CustomerId $Ids.CustomerId -Name 'SQL-INTRUDER' -Confirm:$false }
            'Save-SqlWizardAppDraft'     = { param ($Ids) Save-SqlWizardAppDraft -DefinitionId $Ids.DefinitionId -Step 8 -Value @{ maxDop = '4' } -CurrentStep 8 -Confirm:$false }
            'Save-SqlWizardAppVersion'   = { param ($Ids) Save-SqlWizardAppVersion -DefinitionId $Ids.DefinitionId -Confirm:$false }
            'New-SqlWizardAppPackage'    = { param ($Ids) New-SqlWizardAppPackage -DefinitionId $Ids.DefinitionId -Version 1 -Confirm:$false }
            'Copy-SqlWizardAppDefinition' = { param ($Ids) Copy-SqlWizardAppDefinition -DefinitionId $Ids.DefinitionId -Name 'SQL-CLONED' -Confirm:$false }
            'Remove-SqlWizardAppProfileOverride' = { param ($Ids) Remove-SqlWizardAppProfileOverride -DefinitionId $Ids.DefinitionId -Confirm:$false }
        }
        $script:adminCommands = [ordered]@{
            'New-SqlWizardAppCustomer'     = { param ($Ids) New-SqlWizardAppCustomer -Name 'Intruder' -ReaderGroup 'BUILTIN\Users' -AuthorGroup 'BUILTIN\Administrators' -Confirm:$false }
            'Disable-SqlWizardAppCustomer' = { param ($Ids) Disable-SqlWizardAppCustomer -Id $Ids.CustomerId -Confirm:$false }
            'Enable-SqlWizardAppCustomer'  = { param ($Ids) Enable-SqlWizardAppCustomer -Id $Ids.CustomerId -Confirm:$false }
            'Set-SqlWizardAppCustomer'     = { param ($Ids) Set-SqlWizardAppCustomer -Id $Ids.CustomerId -ReaderGroup 'BUILTIN\Users' -Confirm:$false }
            'Set-SqlWizardAppSqlVersion'   = { param ($Ids) Set-SqlWizardAppSqlVersion -Version '2030' -ExtendedEnd '2040-01-01' -DbatoolsSupported $true -Confirm:$false }
            'Save-SqlWizardAppToolArchive' = { param ($Ids) Save-SqlWizardAppToolArchive -Name 'WhoIsActive' -Path 'TestDrive:\none.zip' -Confirm:$false }
            'Set-SqlWizardAppSsmsVersion'         = { param ($Ids) Set-SqlWizardAppSsmsVersion -Version '22.13.2' -Confirm:$false }
            'Set-SqlWizardAppSoftwareManagedBy'   = { param ($Ids) Set-SqlWizardAppSoftwareManagedBy -CustomerId $Ids.CustomerId -ManagedBy MSP -Confirm:$false }
            # The step library is the MSP's (plan P18); a customer's steps change only for its step maintainers (P35), whose own tests cover them.
            'Get-SqlWizardAppStepLibrary'         = { param ($Ids) Get-SqlWizardAppStepLibrary }
            'Get-SqlWizardAppStepSource'          = { param ($Ids) Get-SqlWizardAppStepSource }
            'Add-SqlWizardAppStepSource'          = { param ($Ids) Add-SqlWizardAppStepSource -Name 'Intruder' -Kind Folder -Location 'D:\Steps' -Confirm:$false }
            'Remove-SqlWizardAppStepSource'       = { param ($Ids) Remove-SqlWizardAppStepSource -Id $Ids.CustomerId -Confirm:$false }
            'Find-SqlWizardAppStepModule'         = { param ($Ids) Find-SqlWizardAppStepModule -SourceId $Ids.CustomerId }
            'Import-SqlWizardAppStepModule'       = { param ($Ids) Import-SqlWizardAppStepModule -SourceId $Ids.CustomerId -ModuleName 'SqlInstallSteps.Intruder' -Version '1.0.0' -Confirm:$false }
            'Set-SqlWizardAppStepModuleStatus'    = { param ($Ids) Set-SqlWizardAppStepModuleStatus -ModuleVersionId $Ids.CustomerId -Status Retired -Confirm:$false }
            'Set-SqlWizardAppCustomerStep'        = { param ($Ids) Set-SqlWizardAppCustomerStep -CustomerId $Ids.CustomerId -StepVersionId $Ids.DefinitionId -State Enabled -Confirm:$false }
            'Get-SqlWizardAppStepReadme'          = { param ($Ids) Get-SqlWizardAppStepReadme -StepVersionId $Ids.DefinitionId }
        }
        # Commands without customer data: they read reference data, the page, a node, AD, the tool archives, or the required SSMS version, never a customer's records.
        # The setting catalog and the baseline profile hold no customer data either, and the Show functions
        # only draw what the page passes them; their buttons call Set-SqlWizardAppProfileSetting, covered above.
        # Get-SqlWizardAppProfileEditorInput and Get-SqlWizardAppProfileEditorPolicy read the fields of the page only, and
        # Show-SqlWizardAppPolicyRule and Show-SqlWizardAppPolicyRuleAdder draw the rules the page passes them; Show-SqlWizardAppStepImportResult
        # and Show-SqlWizardAppStepDetail draw an import result and a library step the page passes them; Show-SqlWizardAppRequestPreview draws the requests.md text the page passes it.
        # Show-SqlWizardAppCustomerSoftware draws the software values the page passes it; its buttons call the software commands, covered below.
        # Show-SqlWizardAppResultImport draws an import the page passes it, and Show-SqlWizardAppResultUpload draws a button whose dialog calls Import-SqlWizardAppResultFile, covered below.
        $script:exemptCommands = 'Show-SqlWizardAppRequestPreview', 'Get-SqlWizardAppCollation', 'Get-SqlWizardAppSqlVersion', 'Get-SqlWizardAppStepInput', 'Get-SqlWizardAppNodeFact', 'Get-SqlWizardAppSpnCheck', 'Get-SqlWizardAppToolArchive', 'Get-SqlWizardAppSsmsVersion', 'Get-SqlWizardAppProfileSettingCatalog', 'Get-SqlWizardAppBaselineProfile', 'Get-SqlWizardAppProfileEditorInput', 'Show-SqlWizardAppProfileEditor', 'Get-SqlWizardAppProfileEditorPolicy', 'Show-SqlWizardAppPolicyRule', 'Show-SqlWizardAppPolicyRuleAdder', 'Show-SqlWizardAppStepImportResult', 'Show-SqlWizardAppStepDetail', 'Get-SqlWizardAppProfileEditorMode', 'Show-SqlWizardAppResultImport', 'Show-SqlWizardAppResultUpload', 'Show-SqlWizardAppCustomerSoftware'
    }

    BeforeEach {
        Mock -ModuleName $script:moduleName -CommandName Get-PSURole -MockWith { }
        Mock -ModuleName $script:moduleName -CommandName New-PSURole -MockWith { }
        Mock -ModuleName $script:moduleName -CommandName Remove-PSURole -MockWith { }
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
        Set-PSFConfig -FullName 'SqlInstallWizard.Package.OutputPath' -Value $script:originalOutput
    }

    It 'Covers every exported app command' {
        $exported = @(Get-Command -Module $script:moduleName -Name '*-SqlWizardApp*').Name
        $covered = @($script:readCommands.Keys) + @($script:writeCommands.Keys) + @($script:adminCommands.Keys) + @($script:profileCommands.Keys) + @('Get-SqlWizardAppCustomer', 'Get-SqlWizardAppDefinition', 'Get-SqlWizardAppProfileLayer', 'Get-SqlWizardAppProfileEditor', 'Get-SqlWizardAppOwnerTeam', 'Get-SqlWizardAppSigningKey', 'Import-SqlWizardAppPrerequisiteResult', 'Import-SqlWizardAppResultFile', 'Get-SqlWizardAppNodeInventory', 'Get-SqlWizardAppCustomerSoftware') + @($script:requestCommands.Keys) + @($script:softwareCommands.Keys) + $script:exemptCommands

        $exported | Where-Object -FilterScript { $_ -notin $covered } | Should -BeNullOrEmpty -Because 'a new app command needs an isolation case or a reason to be exempt'
    }

    Context 'A Fabrikam author' {
        BeforeAll {
            $script:caller = @{ User = 'carol'; Roles = @('SqlWizard-User', 'Fabrikam-Author') }
        }

        It 'Sees neither the customer Contoso nor its definitions' {
            $User = $script:caller.User
            $Roles = $script:caller.Roles

            @(Get-SqlWizardAppCustomer).Name | Should -Be @('Fabrikam')
            Get-SqlWizardAppDefinition | Should -BeNullOrEmpty
            Get-SqlWizardAppDefinition -CustomerId $script:ids.CustomerId | Should -BeNullOrEmpty
            Get-SqlWizardAppDefinition -Id $script:ids.DefinitionId | Should -BeNullOrEmpty
            Get-SqlWizardAppProfileLayer | Should -BeNullOrEmpty
            Get-SqlWizardAppProfileLayer -CustomerId $script:ids.CustomerId | Should -BeNullOrEmpty
            Get-SqlWizardAppOwnerTeam -CustomerId $script:ids.CustomerId | Should -BeNullOrEmpty
            Get-SqlWizardAppSigningKey -ProfileId $script:ids.ProfileId | Should -BeNullOrEmpty
        }

        It 'Sees no Contoso request and cannot mark one done or download its script' {
            $User = $script:caller.User
            $Roles = $script:caller.Roles
            $before = & $script:getState

            @(Get-SqlWizardAppRequestCustomer).Name | Should -Be @('Fabrikam')
            Get-SqlWizardAppPrerequisiteRequest -CustomerId $script:ids.CustomerId | Should -BeNullOrEmpty
            foreach ($command in 'Complete-SqlWizardAppPrerequisiteRequest', 'Get-SqlWizardAppRequestScript') {
                $unknownError = { & $script:requestCommands[$command] $script:unknownIds } | Should -Throw -PassThru
                { & $script:requestCommands[$command] $script:ids } | Should -Throw -ExceptionType $unknownError.Exception.GetType()
            }
            # WP16: a result file of a Contoso package is refused like one of an unknown package.
            $entry = @{ requestKey = $script:ids.RequestId; team = 'AD'; step = 'GmsaAccount'; title = 'gMSA'; outcome = 'Fulfilled' }
            $contosoResult = Import-SqlWizardAppPrerequisiteResult -Content (New-SqlWizardTestCheckResult -DefinitionName 'SQL-Contoso' -ContentHash 'HASH' -Request $entry -Unsigned)
            $unknownResult = Import-SqlWizardAppPrerequisiteResult -Content (New-SqlWizardTestCheckResult -DefinitionName 'SQL-Contoso' -ContentHash 'UNKNOWN' -Request $entry -Unsigned)
            $contosoResult.Accepted | Should -BeFalse
            ($contosoResult.Checks | Where-Object -Property Name -EQ 'Package').Detail | Should -BeExactly ($unknownResult.Checks | Where-Object -Property Name -EQ 'Package').Detail.Replace('UNKNOWN', 'HASH')
            # WP17: an inventory of a Contoso package too, and no Contoso inventory is visible.
            $contosoInventory = Import-SqlWizardAppResultFile -Content (New-SqlWizardTestInventory -DefinitionName 'SQL-Contoso' -ContentHash 'HASH' -Node @('SQL-Contoso-N1') -Unsigned)
            $unknownInventory = Import-SqlWizardAppResultFile -Content (New-SqlWizardTestInventory -DefinitionName 'SQL-Contoso' -ContentHash 'UNKNOWN' -Node @('SQL-Contoso-N1') -Unsigned)
            $contosoInventory.Accepted | Should -BeFalse
            ($contosoInventory.Checks | Where-Object -Property Name -EQ 'Package').Detail | Should -BeExactly ($unknownInventory.Checks | Where-Object -Property Name -EQ 'Package').Detail.Replace('UNKNOWN', 'HASH')
            Get-SqlWizardAppNodeInventory -CustomerId $script:ids.CustomerId | Should -BeNullOrEmpty

            & $script:getState | Should -BeExactly $before
        }

        It 'Sees no software of Contoso and gets the error of an unknown customer from its software commands' {
            $User = $script:caller.User
            $Roles = $script:caller.Roles
            $before = & $script:getState

            Get-SqlWizardAppCustomerSoftware -CustomerId $script:ids.CustomerId | Should -BeNullOrEmpty
            @(Get-SqlWizardAppCustomerSoftware -SkipArchives).CustomerName | Should -Be @('Fabrikam')
            foreach ($command in $script:softwareCommands.Keys) {
                $unknownError = { & $script:softwareCommands[$command] $script:unknownIds } | Should -Throw -PassThru
                { & $script:softwareCommands[$command] $script:ids } | Should -Throw -ExceptionType $unknownError.Exception.GetType() -ExpectedMessage $unknownError.Exception.Message.Replace($script:unknownIds.CustomerId, $script:ids.CustomerId) -Because "$command must not tell Contoso from an unknown customer"
            }

            & $script:getState | Should -BeExactly $before
        }

        It 'Gets the same error from the profile editor for a Contoso profile as for an unknown one' {
            $User = $script:caller.User
            $Roles = $script:caller.Roles

            $unknownError = { Get-SqlWizardAppProfileEditor -Kind Profile -Id $script:unknownIds.ProfileId } | Should -Throw -PassThru
            { Get-SqlWizardAppProfileEditor -Kind Profile -Id $script:ids.ProfileId } | Should -Throw -ExceptionType $unknownError.Exception.GetType()
        }

        It 'Cannot save the editor of a Contoso profile, and nothing changes' {
            $User = $script:caller.User
            $Roles = $script:caller.Roles
            $before = & $script:getState

            $unknownError = { Set-SqlWizardAppProfileSetting -Kind Profile -Id $script:unknownIds.ProfileId -Values @{ maxDop = '4' } -Confirm:$false } | Should -Throw -PassThru
            { Set-SqlWizardAppProfileSetting -Kind Profile -Id $script:ids.ProfileId -Values @{ maxDop = '4' } -Confirm:$false } | Should -Throw -ExceptionType $unknownError.Exception.GetType()

            & $script:getState | Should -BeExactly $before
        }

        It 'Cannot use <_> on a Contoso profile, gets the error of an unknown ID, and changes nothing' -ForEach @('New-SqlWizardAppProfile', 'Set-SqlWizardAppProfile', 'Set-SqlWizardAppProfileSetting', 'New-SqlWizardAppProfileLayer', 'Set-SqlWizardAppProfileLayer', 'Remove-SqlWizardAppProfileLayer', 'Remove-SqlWizardAppProfile', 'New-SqlWizardAppOwnerTeam', 'Rename-SqlWizardAppOwnerTeam', 'Remove-SqlWizardAppOwnerTeam', 'Set-SqlWizardAppOwnerTeamGroup', 'New-SqlWizardAppSigningKey', 'Revoke-SqlWizardAppSigningKey', 'Test-SqlWizardAppDirectChannel') {
            $User = $script:caller.User
            $Roles = $script:caller.Roles
            $command = $script:profileCommands[$_]
            $before = & $script:getState

            $unknownError = { & $command $script:unknownIds } | Should -Throw -PassThru
            { & $command $script:ids } | Should -Throw -ExceptionType $unknownError.Exception.GetType()

            & $script:getState | Should -BeExactly $before
        }

        It 'Gets the same error from <_> for a Contoso definition as for an unknown one' -ForEach @('Get-SqlWizardAppDraft', 'Get-SqlWizardAppReview', 'Get-SqlWizardAppPackage', 'Get-SqlWizardAppVerification', 'Invoke-SqlWizardAppVerification') {
            $User = $script:caller.User
            $Roles = $script:caller.Roles
            $command = $script:readCommands[$_]

            $unknownError = { & $command $script:unknownIds } | Should -Throw -PassThru
            { & $command $script:ids } | Should -Throw -ExceptionType $unknownError.Exception.GetType()
        }

        It 'Cannot use <_> on Contoso, gets the error of an unknown ID, and changes nothing' -ForEach @('New-SqlWizardAppDefinition', 'Save-SqlWizardAppDraft', 'Save-SqlWizardAppVersion', 'New-SqlWizardAppPackage', 'Copy-SqlWizardAppDefinition', 'Remove-SqlWizardAppProfileOverride') {
            $User = $script:caller.User
            $Roles = $script:caller.Roles
            $command = $script:writeCommands[$_]
            $before = & $script:getState

            $unknownError = { & $command $script:unknownIds } | Should -Throw -PassThru
            { & $command $script:ids } | Should -Throw -ExceptionType $unknownError.Exception.GetType()

            & $script:getState | Should -BeExactly $before
        }
    }

    Context 'A Contoso reader' {
        BeforeAll {
            $script:caller = @{ User = 'bob'; Roles = @('SqlWizard-User', 'Contoso-Reader') }
        }

        It 'Sees the Contoso definition, its review, and its package, without the right to save' {
            $User = $script:caller.User
            $Roles = $script:caller.Roles

            # Req-* is the definition that carries the test request.
            @(Get-SqlWizardAppDefinition | Where-Object -Property Name -NotLike 'Req-*').Name | Should -Be @('SQL-Contoso')
            (Get-SqlWizardAppDraft -DefinitionId $script:ids.DefinitionId).Permission | Should -Be 'Read'
            (Get-SqlWizardAppReview -DefinitionId $script:ids.DefinitionId).CanSave | Should -BeFalse
            @(Get-SqlWizardAppPackage -DefinitionId $script:ids.DefinitionId).Count | Should -Be 1
        }

        It 'Cannot use <_>, gets UnauthorizedAccessException, and changes nothing' -ForEach @('New-SqlWizardAppDefinition', 'Save-SqlWizardAppDraft', 'Save-SqlWizardAppVersion', 'New-SqlWizardAppPackage', 'Copy-SqlWizardAppDefinition', 'Remove-SqlWizardAppProfileOverride') {
            $User = $script:caller.User
            $Roles = $script:caller.Roles
            $before = & $script:getState

            { & $script:writeCommands[$_] $script:ids } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])

            & $script:getState | Should -BeExactly $before
        }
    }

    Context 'Contoso members without the Admin role' {
        It '<User> sees the Contoso profile without the right to change it' -ForEach @(
            @{ User = 'alice'; Roles = @('SqlWizard-User', 'Contoso-Author') }
            @{ User = 'bob'; Roles = @('SqlWizard-User', 'Contoso-Reader') }
        ) {
            $layers = @(Get-SqlWizardAppProfileLayer)
            $layers[0].Profiles.Name | Should -Be @('Prod')
            $layers[0].CanEdit | Should -BeFalse
            (Get-SqlWizardAppProfileEditor -Kind Profile -Id $script:ids.ProfileId).CanEdit | Should -BeFalse
        }

        It '<User> cannot save the editor of the Contoso profile, and nothing changes' -ForEach @(
            @{ User = 'alice'; Roles = @('SqlWizard-User', 'Contoso-Author') }
            @{ User = 'bob'; Roles = @('SqlWizard-User', 'Contoso-Reader') }
        ) {
            $before = & $script:getState

            { Set-SqlWizardAppProfileSetting -Kind Profile -Id $script:ids.ProfileId -Values @{ maxDop = '4' } -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])

            & $script:getState | Should -BeExactly $before
        }

        It '<User> cannot use <Command>, gets UnauthorizedAccessException, and nothing changes' -ForEach @(
            foreach ($command in 'New-SqlWizardAppProfile', 'Set-SqlWizardAppProfile', 'Set-SqlWizardAppProfileSetting', 'New-SqlWizardAppProfileLayer', 'Set-SqlWizardAppProfileLayer', 'Remove-SqlWizardAppProfileLayer', 'Remove-SqlWizardAppProfile', 'New-SqlWizardAppOwnerTeam', 'Rename-SqlWizardAppOwnerTeam', 'Remove-SqlWizardAppOwnerTeam', 'Set-SqlWizardAppOwnerTeamGroup', 'New-SqlWizardAppSigningKey', 'Revoke-SqlWizardAppSigningKey', 'Test-SqlWizardAppDirectChannel') {
                @{ Command = $command; User = 'alice'; Roles = @('SqlWizard-User', 'Contoso-Author') }
                @{ Command = $command; User = 'bob'; Roles = @('SqlWizard-User', 'Contoso-Reader') }
            }
        ) {
            $before = & $script:getState

            { & $script:profileCommands[$Command] $script:ids } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])

            & $script:getState | Should -BeExactly $before
        }

        It '<User> cannot change the baseline profile' -ForEach @(
            @{ User = 'alice'; Roles = @('SqlWizard-User', 'Contoso-Author') }
            @{ User = 'dave'; Roles = @('SqlWizard-User') }
        ) {
            $before = & $script:getState

            { Set-SqlWizardAppProfileSetting -Kind Baseline -Name 'tcpPort' -Value '1500' -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])

            & $script:getState | Should -BeExactly $before
        }
    }

    Context 'Users without the Administrator role' {
        It '<User> cannot use <Command>, and nothing changes' -ForEach @(
            foreach ($command in 'New-SqlWizardAppCustomer', 'Disable-SqlWizardAppCustomer', 'Enable-SqlWizardAppCustomer', 'Set-SqlWizardAppCustomer', 'Set-SqlWizardAppSqlVersion', 'Save-SqlWizardAppToolArchive', 'Set-SqlWizardAppSoftwareManagedBy', 'Get-SqlWizardAppStepLibrary', 'Get-SqlWizardAppStepSource', 'Add-SqlWizardAppStepSource', 'Remove-SqlWizardAppStepSource', 'Find-SqlWizardAppStepModule', 'Import-SqlWizardAppStepModule', 'Set-SqlWizardAppStepModuleStatus', 'Set-SqlWizardAppCustomerStep', 'Get-SqlWizardAppStepReadme') {
                @{ Command = $command; User = 'alice'; Roles = @('SqlWizard-User', 'Contoso-Author') }
                @{ Command = $command; User = 'dave'; Roles = @('SqlWizard-User') }
            }
        ) {
            $before = & $script:getState

            { & $script:adminCommands[$Command] $script:ids } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])

            & $script:getState | Should -BeExactly $before
            Should -Invoke -ModuleName $script:moduleName -CommandName New-PSURole -Times 0 -Exactly
            Should -Invoke -ModuleName $script:moduleName -CommandName Remove-PSURole -Times 0 -Exactly
        }
    }

    Context 'A user without customer roles' {
        It 'Sees no customer and no definition' {
            $User = 'dave'
            $Roles = @('SqlWizard-User')

            Get-SqlWizardAppCustomer | Should -BeNullOrEmpty
            Get-SqlWizardAppDefinition | Should -BeNullOrEmpty
            { Get-SqlWizardAppDraft -DefinitionId $script:ids.DefinitionId } | Should -Throw
        }
    }
}
