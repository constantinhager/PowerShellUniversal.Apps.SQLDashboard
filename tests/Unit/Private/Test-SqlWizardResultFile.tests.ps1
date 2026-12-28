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
# The outcomes of each check are also covered by the import tests of both kinds of file.
Describe 'Test-SqlWizardResultFile' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'result-file.db')
        $script:signing = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $environment = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Prod' -Confirm:$false
            $null = Set-SqlWizardProfile -Context $Data.Admin -Id $prod.Id -VerificationChannel Manual -Confirm:$false
            $key = New-SqlWizardSigningKey -Context $Data.Admin -ProfileId $prod.Id -StoreSecret { } -Confirm:$false
            [pscustomobject]@{ ProdId = $prod.Id; KeyId = $key.KeyId; Secret = $key.Secret }
        }
        $script:version = New-SqlWizardTestInventoryPackage -Data $script:data -Name 'SQL-FILE' -ProfileId $script:signing.ProdId -ContentHash 'HASH-FILE'
        Mock -ModuleName $script:moduleName -CommandName Get-SqlWizardSigningSecret -MockWith { $script:signing.Secret }
        $script:test = {
            param ([object]$Context, [string]$Text, [string]$Format)
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $Context; Text = $Text; Format = $Format } -ScriptBlock {
                param ($Context, $Text, $Format)
                Test-SqlWizardResultFile -Context $Context -Content $Text -Format $Format
            }
        }
    }

    It 'Passes every check of a signed inventory and returns the package and the key' {
        $text = New-SqlWizardTestInventory -DefinitionName 'SQL-FILE' -ContentHash 'HASH-FILE' -Node @($script:version.NodeName) -Key $script:signing.Secret -KeyId $script:signing.KeyId

        $test = & $script:test $script:data.ContosoAuthor $text 'SqlWizardInventory/1'

        $test.Stopped | Should -BeFalse
        @($test.Checks.Values | Where-Object -Property Passed -NE $true) | Should -BeNullOrEmpty
        $test.Package.CustomerId | Should -BeExactly $script:data.ContosoId
        $test.Key.KeyId | Should -BeExactly $script:signing.KeyId
        $test.Body['nodes'][0]['computerName'] | Should -BeExactly $script:version.NodeName
    }

    It 'Stops at the file when the format is the other kind' {
        $text = New-SqlWizardTestInventory -DefinitionName 'SQL-FILE' -ContentHash 'HASH-FILE' -Node @($script:version.NodeName) -Key $script:signing.Secret

        $test = & $script:test $script:data.ContosoAuthor $text 'SqlWizardCheckResult/1'

        $test.Stopped | Should -BeTrue
        $test.Checks['File'].Passed | Should -BeFalse
        $test.Checks['File'].Detail | Should -BeLike 'It is not a result file of -CheckOnly*'
        $test.Checks['Package'].Passed | Should -BeNullOrEmpty
    }

    It 'Lets a check result through to the owner team, which sees a request, but not an inventory of a stranger' {
        $checkText = New-SqlWizardTestCheckResult -DefinitionName 'SQL-FILE' -ContentHash 'HASH-FILE' -Key $script:signing.Secret -KeyId $script:signing.KeyId
        $inventoryText = New-SqlWizardTestInventory -DefinitionName 'SQL-FILE' -ContentHash 'HASH-FILE' -Node @($script:version.NodeName) -Key $script:signing.Secret

        (& $script:test $script:data.AdMember $checkText 'SqlWizardCheckResult/1').Checks['Package'].Passed | Should -BeTrue
        (& $script:test $script:data.FabrikamAuthor $inventoryText 'SqlWizardInventory/1').Checks['Package'].Passed | Should -BeFalse
    }

    It 'Refuses a nonce that an accepted file of the other kind used' {
        $nonce = [guid]::NewGuid().ToString()
        $inventoryText = New-SqlWizardTestInventory -DefinitionName 'SQL-FILE' -ContentHash 'HASH-FILE' -Node @($script:version.NodeName) -Key $script:signing.Secret -KeyId $script:signing.KeyId -Nonce $nonce
        $accepted = InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $script:data.ContosoAuthor; Text = $inventoryText } -ScriptBlock {
            param ($Context, $Text)
            Import-SqlWizardInventory -Context $Context -Content $Text
        }
        $accepted.Accepted | Should -BeTrue
        $checkText = New-SqlWizardTestCheckResult -DefinitionName 'SQL-FILE' -ContentHash 'HASH-FILE' -Key $script:signing.Secret -KeyId $script:signing.KeyId -Nonce $nonce

        $test = & $script:test $script:data.ContosoAuthor $checkText 'SqlWizardCheckResult/1'

        $test.Checks['Nonce'].Passed | Should -BeFalse
        $test.Checks['Nonce'].Detail | Should -BeLike 'This file was uploaded before, by alice*'
    }
}
