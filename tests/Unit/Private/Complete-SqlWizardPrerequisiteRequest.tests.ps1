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
Describe 'Complete-SqlWizardPrerequisiteRequest' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeEach {
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath "complete-$([guid]::NewGuid()).db")
    }

    It 'Sets the request Attested with the note in the timeline' {
        $request = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            Complete-SqlWizardPrerequisiteRequest -Context $Data.AdMember -Id $Data.RequestIds.GmsaRequest -Note "Created with Request-AD.ps1,`n change CHG-4711." -Confirm:$false
        }
        $request.Status | Should -BeExactly 'Attested'
        $request.Open | Should -BeFalse
        $request.Events[-1].Status | Should -BeExactly 'Attested'
        $request.Events[-1].Message | Should -BeExactly 'Marked done by adteam1: Created with Request-AD.ps1, change CHG-4711.'
        $request.Events[-1].Source | Should -BeExactly 'adteam1'
    }

    It 'Refuses a reader with UnauthorizedAccessException' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { Complete-SqlWizardPrerequisiteRequest -Context $Data.ContosoReader -Id $Data.RequestIds.GmsaRequest -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }

    It 'Gives a member of another team the error of an unknown ID' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { Complete-SqlWizardPrerequisiteRequest -Context $Data.NetworkMember -Id $Data.RequestIds.GmsaRequest -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
            { Complete-SqlWizardPrerequisiteRequest -Context $Data.NetworkMember -Id ([guid]::NewGuid().ToString()) -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }

    It 'Refuses a request that is not open' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { Complete-SqlWizardPrerequisiteRequest -Context $Data.AdMember -Id $Data.RequestIds.DoneRequest -Confirm:$false } | Should -Throw -ExpectedMessage '*is Attested*'
        }
    }
}
