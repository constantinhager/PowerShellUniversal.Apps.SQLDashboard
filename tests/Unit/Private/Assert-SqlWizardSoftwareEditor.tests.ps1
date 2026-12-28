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
Describe 'Assert-SqlWizardSoftwareEditor' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'software-editor.db')
        $script:assert = {
            param ([object]$Context, [string]$CustomerId)
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $Context; CustomerId = $CustomerId } -ScriptBlock {
                param ($Context, $CustomerId)
                Assert-SqlWizardSoftwareEditor -Context $Context -CustomerId $CustomerId -SkipArchives
            }
        }
    }

    It 'Returns the values to the Administrator for a customer the MSP manages' {
        (& $script:assert $script:data.Admin $script:data.ContosoId).CustomerName | Should -BeExactly 'Contoso'
    }

    It 'Refuses a customer the caller has no role for with the message of an unknown one' {
        $unknown = [guid]::NewGuid().ToString()
        $unknownError = { & $script:assert $script:data.FabrikamAuthor $unknown } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException]) -PassThru

        { & $script:assert $script:data.FabrikamAuthor $script:data.ContosoId } | Should -Throw -ExpectedMessage $unknownError.Exception.Message.Replace($unknown, $script:data.ContosoId) -ExceptionType ([System.Management.Automation.ItemNotFoundException])
    }

    It 'Names who changes the software when the caller sees the customer but may not' {
        { & $script:assert $script:data.ContosoAdmin $script:data.ContosoId } | Should -Throw -ExpectedMessage 'The MSP manages the software of Contoso; only a PSU Administrator changes it, on Administration > Software.' -ExceptionType ([System.UnauthorizedAccessException])
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Set-SqlWizardCustomerSoftwareManagedBy -Context $Data.Admin -Id $Data.ContosoId -ManagedBy Customer -Confirm:$false
        }

        { & $script:assert $script:data.ContosoAuthor $script:data.ContosoId } | Should -Throw -ExpectedMessage 'Contoso manages its software; only its Admin role or a PSU Administrator changes it, on Customer > Software.' -ExceptionType ([System.UnauthorizedAccessException])
        (& $script:assert $script:data.Admin $script:data.ContosoId).CanEdit | Should -BeTrue
        (& $script:assert $script:data.ContosoAdmin $script:data.ContosoId).CanEdit | Should -BeTrue
    }
}
