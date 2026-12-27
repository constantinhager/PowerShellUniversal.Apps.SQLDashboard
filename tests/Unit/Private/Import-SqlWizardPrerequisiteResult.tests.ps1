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
Describe 'Import-SqlWizardPrerequisiteResult' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'check-results.db')
        # Contoso's layer Environment: Prod sets the manual channel and owns a key.
        $script:signing = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $environment = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Prod' -Confirm:$false
            $null = Set-SqlWizardProfile -Context $Data.Admin -Id $prod.Id -VerificationChannel Manual -Confirm:$false
            $key = New-SqlWizardSigningKey -Context $Data.Admin -ProfileId $prod.Id -StoreSecret { } -Confirm:$false
            [pscustomobject]@{ ProdId = $prod.Id; KeyId = $key.KeyId; Secret = $key.Secret; SecretName = $key.SecretName }
        }
        $script:version = New-SqlWizardTestDefinitionVersion -Context $script:data.Admin -CustomerId $script:data.ContosoId -Name 'SQL-SIGNED' -ProfileId $script:signing.ProdId
        $null = New-SqlWizardTestRequest -Context $script:data.Admin -CustomerId $script:data.ContosoId -OwnerTeamId $script:data.AdTeamId -Version $script:version -Title 'Seed'
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $script:data.Admin; VersionId = $script:version.Id } -ScriptBlock {
            param ($Context, $VersionId)
            $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
            try {
                $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{ VersionId = $VersionId } -CommandText "UPDATE Package SET ContentHash = 'HASH-SIGNED' WHERE DefinitionVersionId = `$VersionId;"
            }
            finally {
                $connection.Dispose()
            }
        }
        Mock -ModuleName $script:moduleName -CommandName Get-SqlWizardSigningSecret -MockWith {
            if ($Name -eq $script:signing.SecretName) { $script:signing.Secret } else { throw [System.Management.Automation.ItemNotFoundException]::new('No such secret.') }
        }

        $script:newRequest = {
            param ([string]$TeamId, [string]$Status = 'Sent', [string]$Title = 'Create the gMSA sqlsigned$')
            New-SqlWizardTestRequest -Context $script:data.Admin -CustomerId $script:data.ContosoId -OwnerTeamId $TeamId -Version $script:version -Title $Title -Status $Status
        }
        $script:entry = {
            param ([string]$Id, [string]$Team, [string]$Outcome)
            @{ requestKey = $Id; team = $Team; step = 'GmsaAccount'; title = "Request $Id"; outcome = $Outcome }
        }
        $script:file = {
            param ([hashtable[]]$Request, [datetime]$CollectedAt = [datetime]::UtcNow)
            New-SqlWizardTestCheckResult -DefinitionName 'SQL-SIGNED' -ContentHash 'HASH-SIGNED' -Request $Request -Key $script:signing.Secret -KeyId $script:signing.KeyId -CollectedAt $CollectedAt
        }
        $script:import = {
            param ([object]$Context, [string]$Text, [datetime]$Now = [datetime]::UtcNow)
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $Context; Text = $Text; Now = $Now } -ScriptBlock {
                param ($Context, $Text, $Now)
                Import-SqlWizardPrerequisiteResult -Context $Context -Content $Text -FileName 'prerequisites-test.json' -Now $Now
            }
        }
        $script:request = {
            param ([string]$Id)
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $script:data.Admin; Id = $Id } -ScriptBlock {
                param ($Context, $Id)
                Get-SqlWizardPrerequisiteRequest -Context $Context -Id $Id
            }
        }
        $script:check = {
            param ([object]$Result, [string]$Name)
            $Result.Checks | Where-Object -Property Name -EQ $Name
        }
    }

    It 'Accepts a signed result, sets Fulfilled Verified and an open request not done yet Checking for every team, and records it' {
        $gmsaId = & $script:newRequest $script:data.AdTeamId
        $ipId = & $script:newRequest $script:data.NetworkTeamId 'Sent' 'Reserve the IP address'
        $before = Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table CheckResult

        $result = & $script:import $script:data.AdMember (& $script:file @((& $script:entry $gmsaId 'AD' 'Fulfilled'), (& $script:entry $ipId 'Network' 'Open')))

        $result.Accepted | Should -BeTrue
        @($result.Checks | Where-Object -Property Passed -NE $true) | Should -BeNullOrEmpty
        $result.KeyId | Should -BeExactly $script:signing.KeyId
        $result.ProfileName | Should -BeExactly 'Environment Prod'
        ($result.Changes | Where-Object -Property RequestId -EQ $gmsaId).To | Should -BeExactly 'Verified'
        ($result.Changes | Where-Object -Property RequestId -EQ $ipId).To | Should -BeExactly 'Checking'
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table CheckResult | Should -Be ($before + 1)
        $gmsa = & $script:request $gmsaId
        $gmsa.Status | Should -BeExactly 'Verified'
        $gmsa.LastChange.Message | Should -BeLike 'Verified by the result of LAB\sqlinstall on RUN1*uploaded by adteam1*'
        (& $script:request $ipId).Status | Should -BeExactly 'Checking'
        (& $script:request $ipId).LastChange.Message | Should -BeLike 'Not done yet, checked by the result of*'
    }

    It 'Refuses the same file a second time and changes nothing' {
        $gmsaId = & $script:newRequest $script:data.AdTeamId
        $text = & $script:file @(& $script:entry $gmsaId 'AD' 'Fulfilled')
        $null = & $script:import $script:data.AdMember $text
        $before = Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table RequestEvent

        $result = & $script:import $script:data.AdMember $text

        $result.Accepted | Should -BeFalse
        (& $script:check $result 'Nonce').Passed | Should -BeFalse
        (& $script:check $result 'Nonce').Detail | Should -BeLike '*uploaded before, by adteam1*'
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table RequestEvent | Should -Be $before
    }

    It 'Refuses a file whose body was changed after signing' {
        $gmsaId = & $script:newRequest $script:data.AdTeamId
        $text = (& $script:file @(& $script:entry $gmsaId 'AD' 'Open')).Replace('"outcome": "Open"', '"outcome": "Fulfilled"')

        $result = & $script:import $script:data.AdMember $text

        $result.Accepted | Should -BeFalse
        (& $script:check $result 'Signature').Passed | Should -BeFalse
        (& $script:check $result 'Signature').Detail | Should -BeLike '*matches no key of Environment Prod*'
        (& $script:request $gmsaId).Status | Should -BeExactly 'Sent'
    }

    It 'Refuses an unsigned file and says the run host has no key' {
        $gmsaId = & $script:newRequest $script:data.AdTeamId
        $text = New-SqlWizardTestCheckResult -DefinitionName 'SQL-SIGNED' -ContentHash 'HASH-SIGNED' -Request @(& $script:entry $gmsaId 'AD' 'Fulfilled') -Unsigned

        $result = & $script:import $script:data.AdMember $text

        $result.Accepted | Should -BeFalse
        (& $script:check $result 'Signature').Detail | Should -BeLike '*unsigned*SqlWizardResultKey*'
    }

    It 'Refuses a result collected more than 24 hours ago' {
        $gmsaId = & $script:newRequest $script:data.AdTeamId

        $result = & $script:import $script:data.AdMember (& $script:file @(& $script:entry $gmsaId 'AD' 'Fulfilled') ([datetime]::UtcNow.AddHours(-50)))

        $result.Accepted | Should -BeFalse
        (& $script:check $result 'Fresh').Passed | Should -BeFalse
        (& $script:check $result 'Fresh').Detail | Should -BeLike '*50 hours ago: run -CheckOnly again.'
        (& $script:check $result 'Signature').Passed | Should -BeTrue
    }

    It 'Refuses an unknown content hash the same way as a package the uploader does not see' {
        $gmsaId = & $script:newRequest $script:data.AdTeamId
        $text = New-SqlWizardTestCheckResult -DefinitionName 'SQL-SIGNED' -ContentHash 'UNKNOWN' -Request @(& $script:entry $gmsaId 'AD' 'Fulfilled') -Key $script:signing.Secret

        $unknown = & $script:import $script:data.AdMember $text
        $hidden = & $script:import $script:data.FabrikamAuthor (& $script:file @(& $script:entry $gmsaId 'AD' 'Fulfilled'))

        foreach ($result in $unknown, $hidden) {
            $result.Accepted | Should -BeFalse
            (& $script:check $result 'Package').Passed | Should -BeFalse
            (& $script:check $result 'Signature').Passed | Should -BeNullOrEmpty
        }
        (& $script:check $hidden 'Package').Detail | Should -BeLike 'No generated package of a customer whose requests you see*'
    }

    It 'Refuses a key that is no longer accepted' {
        $gmsaId = & $script:newRequest $script:data.AdTeamId
        $later = [datetime]::UtcNow.AddDays(91)

        $result = & $script:import $script:data.AdMember (& $script:file @(& $script:entry $gmsaId 'AD' 'Fulfilled') $later) $later

        $result.Accepted | Should -BeFalse
        (& $script:check $result 'Signature').Passed | Should -BeTrue
        (& $script:check $result 'Key').Passed | Should -BeFalse
        (& $script:check $result 'Key').Detail | Should -BeLike "The key $($script:signing.KeyId) is no longer accepted*"
    }

    It 'Refuses a file that names a request the definition does not have' {
        $result = & $script:import $script:data.AdMember (& $script:file @(& $script:entry ([guid]::NewGuid().ToString()) 'AD' 'Fulfilled'))

        $result.Accepted | Should -BeFalse
        (& $script:check $result 'Requests').Passed | Should -BeFalse
    }

    It 'Refuses a result of a version whose profiles set no channel' {
        $text = New-SqlWizardTestCheckResult -DefinitionName 'SQL-REQ' -ContentHash 'HASH' -Request @(& $script:entry $script:data.RequestIds.GmsaRequest 'AD' 'Fulfilled') -Key $script:signing.Secret

        $result = & $script:import $script:data.AdMember $text

        $result.Accepted | Should -BeFalse
        (& $script:check $result 'Package').Passed | Should -BeTrue
        (& $script:check $result 'Signature').Detail | Should -BeLike '*sets a verification channel*'
    }

    It 'Refuses a file that is not a result file of -CheckOnly' -ForEach @(
        @{ Text = 'not json' }
        @{ Text = '{"format":"Other","body":{}}' }
        @{ Text = '{"format":"SqlWizardCheckResult/1","signature":"","body":{"version":1}}' }
    ) {
        $result = & $script:import $script:data.AdMember $Text

        $result.Accepted | Should -BeFalse
        (& $script:check $result 'File').Passed | Should -BeFalse
        (& $script:check $result 'Package').Passed | Should -BeNullOrEmpty
    }

    It 'Lets the latest check win, also after Attested or Verified, and keeps the status for an older result (P54)' {
        $doneId = & $script:newRequest $script:data.AdTeamId 'Attested'
        $now = [datetime]::UtcNow

        $first = & $script:import $script:data.AdMember (& $script:file @(& $script:entry $doneId 'AD' 'Fulfilled') $now.AddMinutes(-30))
        $second = & $script:import $script:data.AdMember (& $script:file @(& $script:entry $doneId 'AD' 'Open') $now.AddMinutes(-10))
        $older = & $script:import $script:data.AdMember (& $script:file @(& $script:entry $doneId 'AD' 'Fulfilled') $now.AddMinutes(-20))

        $first.Changes[0].From | Should -BeExactly 'Attested'
        $first.Changes[0].To | Should -BeExactly 'Verified'
        $second.Changes[0].To | Should -BeExactly 'CheckFailed'
        $older.Accepted | Should -BeTrue
        $older.Changes[0].Changed | Should -BeFalse
        $older.Changes[0].Note | Should -BeLike 'A later check exists*'
        (& $script:request $doneId).Status | Should -BeExactly 'CheckFailed'
    }

    It 'Keeps the status of a cancelled request and of an outcome that was not checked' {
        $cancelledId = & $script:newRequest $script:data.AdTeamId 'Cancelled'
        $openId = & $script:newRequest $script:data.AdTeamId

        $result = & $script:import $script:data.AdMember (& $script:file @((& $script:entry $cancelledId 'AD' 'Fulfilled'), (& $script:entry $openId 'AD' 'Error')))

        $result.Accepted | Should -BeTrue
        ($result.Changes | Where-Object -Property RequestId -EQ $cancelledId).To | Should -BeExactly 'Cancelled'
        ($result.Changes | Where-Object -Property RequestId -EQ $openId).Note | Should -BeExactly 'Error, unchanged'
        (& $script:request $openId).Status | Should -BeExactly 'Sent'
    }
}
