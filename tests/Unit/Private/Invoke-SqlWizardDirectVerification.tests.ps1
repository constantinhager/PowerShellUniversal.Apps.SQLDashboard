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
Describe 'Invoke-SqlWizardDirectVerification' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'direct.db')
        $script:prodId = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $environment = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Prod' -Confirm:$false
            $null = Set-SqlWizardProfile -Context $Data.Admin -Id $prod.Id -VerificationChannel Direct -Confirm:$false
            $prod.Id
        }
        $script:version = New-SqlWizardTestDefinitionVersion -Context $script:data.Admin -CustomerId $script:data.ContosoId -Name 'SQL-DIRECT' -ProfileId $script:prodId
        $script:newRequest = {
            param ([object]$Version, [string]$Title, [string]$Status = 'Sent', [string]$CheckData = '{"kind":"Gmsa","domain":"contoso.com","samAccountName":"sqldirect$","allowed":["SQLN1$"]}')
            $id = New-SqlWizardTestRequest -Context $script:data.Admin -CustomerId $script:data.ContosoId -OwnerTeamId $script:data.AdTeamId -Version $Version -Title $Title -Status $Status
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $script:data.Admin; Id = $id; CheckData = $CheckData } -ScriptBlock {
                param ($Context, $Id, $CheckData)
                $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
                try {
                    $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{ Id = $Id; CheckData = $(if ($CheckData) { $CheckData } else { $null }) } -CommandText 'UPDATE PrerequisiteRequest SET CheckData = $CheckData WHERE Id = $Id;'
                }
                finally {
                    $connection.Dispose()
                }
            }
            $id
        }
        $script:ids = @{
            Created  = & $script:newRequest $script:version 'Create the gMSA'
            Spn      = & $script:newRequest $script:version 'Register the SPNs'
            Attested = & $script:newRequest $script:version 'Marked done' 'Attested'
            Broken   = & $script:newRequest $script:version 'AD unreachable'
            Custom   = & $script:newRequest $script:version 'Custom step' 'Sent' ''
            Verified = & $script:newRequest $script:version 'Already verified' 'Verified'
            Manual   = & $script:newRequest $script:data.Version 'Manual channel'
        }
        Mock -ModuleName $script:moduleName -CommandName Test-SqlWizardDirectCheck -MockWith { [pscustomobject]@{ Outcome = 'Fulfilled'; Message = 'The gMSA exists.' } }
        $script:run = {
            param ([object]$Context, [string]$DefinitionId, [string]$Trigger = 'User')
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $Context; DefinitionId = $DefinitionId; Trigger = $Trigger } -ScriptBlock {
                param ($Context, $DefinitionId, $Trigger)
                Invoke-SqlWizardDirectVerification -Context $Context -DefinitionId $DefinitionId -Trigger $Trigger
            }
        }
        $script:request = {
            param ([string]$Id)
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $script:data.Admin; Id = $Id } -ScriptBlock {
                param ($Context, $Id)
                Get-SqlWizardPrerequisiteRequest -Context $Context -Id $Id
            }
        }
    }

    It 'Checks the open and attested requests with check data of Direct versions and applies the outcomes' {
        $result = & $script:run $script:data.Admin $script:version.DefinitionId 'Schedule'

        @($result.Results.RequestId) | Should -Not -Contain $script:ids.Custom
        @($result.Results.RequestId) | Should -Not -Contain $script:ids.Verified
        @($result.Results.RequestId) | Should -Not -Contain $script:ids.Manual
        @($result.Results.RequestId | Sort-Object) | Should -Be @(@($script:ids.Created, $script:ids.Spn, $script:ids.Attested, $script:ids.Broken) | Sort-Object)
        (& $script:request $script:ids.Created).Status | Should -BeExactly 'Verified'
        (& $script:request $script:ids.Attested).Status | Should -BeExactly 'Verified'
        $created = & $script:request $script:ids.Created
        $created.LastChange.Message | Should -BeExactly 'Verified by the direct check of the PSU schedule: The gMSA exists.'
        $created.LastChange.Source | Should -BeExactly 'Direct check'
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table VerificationRun | Should -Be 1
    }

    It 'Sets Checking for work not done yet, CheckFailed after Attested, keeps the status on an error, and records the error' {
        $failId = & $script:newRequest $script:version 'Missing SPN'
        $attestedId = & $script:newRequest $script:version 'Marked done, still missing' 'Attested'
        $errorId = & $script:newRequest $script:version 'No AD'
        Mock -ModuleName $script:moduleName -CommandName Test-SqlWizardDirectCheck -ParameterFilter { $Check['samAccountName'] -eq 'missing$' } -MockWith { [pscustomobject]@{ Outcome = 'Open'; Message = 'The gMSA missing$ does not exist.' } }
        Mock -ModuleName $script:moduleName -CommandName Test-SqlWizardDirectCheck -ParameterFilter { $Check['samAccountName'] -eq 'noad$' } -MockWith { [pscustomobject]@{ Outcome = 'Error'; Message = 'AD could not be asked: no module.' } }
        Mock -ModuleName $script:moduleName -CommandName Test-SqlWizardDirectCheck -ParameterFilter { $Check['samAccountName'] -notin 'missing$', 'noad$' } -MockWith { [pscustomobject]@{ Outcome = 'Fulfilled'; Message = 'ok' } }
        foreach ($pair in @(@($failId, 'missing$'), @($attestedId, 'missing$'), @($errorId, 'noad$'))) {
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $script:data.Admin; Id = $pair[0]; Name = $pair[1] } -ScriptBlock {
                param ($Context, $Id, $Name)
                $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
                try {
                    $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{ Id = $Id; CheckData = (ConvertTo-Json -Compress -InputObject @{ kind = 'Gmsa'; samAccountName = $Name; allowed = @() }) } -CommandText 'UPDATE PrerequisiteRequest SET CheckData = $CheckData WHERE Id = $Id;'
                }
                finally {
                    $connection.Dispose()
                }
            }
        }

        $result = & $script:run $script:data.AdMember $script:version.DefinitionId

        ($result.Results | Where-Object -Property RequestId -EQ $failId).To | Should -BeExactly 'Checking'
        (& $script:request $failId).Status | Should -BeExactly 'Checking'
        (& $script:request $failId).LastChange.Message | Should -BeExactly 'Not done yet, checked by the direct check of adteam1: The gMSA missing$ does not exist.'
        (& $script:request $attestedId).Status | Should -BeExactly 'CheckFailed'
        (& $script:request $attestedId).LastChange.Message | Should -BeExactly 'Check failed by the direct check of adteam1: The gMSA missing$ does not exist.'
        (& $script:request $errorId).Status | Should -BeExactly 'Sent'
        $result.Errors | Should -Be @('AD could not be asked: no module.')
    }

    It 'Leaves definitions with Manual upload alone' {
        $result = & $script:run $script:data.Admin $script:data.Version.DefinitionId

        $result.Checked | Should -Be 0
        (& $script:request $script:ids.Manual).Status | Should -BeExactly 'Sent'
    }
}
