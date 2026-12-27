BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
    $script:adStubs = @(Add-SqlWizardTestAdStub)
}

AfterAll {
    foreach ($commandName in $script:adStubs) {
        Remove-Item -Path "Function:\global:$commandName" -ErrorAction SilentlyContinue
    }
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Test-SqlWizardDirectChannel' -Tag 'Unit' {
    BeforeAll {
        $script:test = {
            param ([string]$Domain)
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Domain = $Domain } -ScriptBlock {
                param ($Domain)
                Test-SqlWizardDirectChannel -Domain $Domain
            }
        }
        Mock -ModuleName $script:moduleName -CommandName Get-ADDomain -MockWith { [pscustomobject]@{ DNSRoot = 'contoso.com' } }
        Mock -ModuleName $script:moduleName -CommandName Get-ADDomainController -MockWith { [pscustomobject]@{ HostName = @('DC1.contoso.com') } }
        Mock -ModuleName $script:moduleName -CommandName Get-ADObject -MockWith { [pscustomobject]@{ Name = 'sqlerp01' } }
    }

    It 'Succeeds when the domain, a gMSA with its principals, and an SPN can be read' {
        Mock -ModuleName $script:moduleName -CommandName Get-ADServiceAccount -MockWith { [pscustomobject]@{ SamAccountName = 'sqlerp01$'; PrincipalsAllowedToRetrieveManagedPassword = @('CN=SQLN1,DC=contoso,DC=com') } }

        $result = & $script:test 'contoso.com'

        $result.Success | Should -BeTrue
        $result.Lines | Should -Contain 'Domain contoso.com, domain controller DC1.contoso.com.'
        Should -Invoke -ModuleName $script:moduleName -CommandName Get-ADDomain -ParameterFilter { $Server -eq 'contoso.com' }
    }

    It 'Fails when the gMSA shows no principals, because the account may not read them' {
        Mock -ModuleName $script:moduleName -CommandName Get-ADServiceAccount -MockWith { [pscustomobject]@{ SamAccountName = 'sqlerp01$'; PrincipalsAllowedToRetrieveManagedPassword = $null } }

        $result = & $script:test ''

        $result.Success | Should -BeFalse
        ($result.Lines -join ' ') | Should -BeLike '*may not read that attribute*'
        Should -Invoke -ModuleName $script:moduleName -CommandName Get-ADDomain -ParameterFilter { -not $Server }
    }

    It 'Fails when the domain cannot be reached' {
        Mock -ModuleName $script:moduleName -CommandName Get-ADDomain -MockWith { throw 'The server is not operational.' }

        $result = & $script:test 'fabrikam.com'

        $result.Success | Should -BeFalse
        $result.Lines[-1] | Should -BeExactly 'The domain fabrikam.com cannot be reached: The server is not operational.'
    }
}
