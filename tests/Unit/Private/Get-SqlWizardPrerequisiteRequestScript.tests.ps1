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
Describe 'Get-SqlWizardPrerequisiteRequestScript' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeEach {
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath "script-$([guid]::NewGuid()).db")
    }

    It 'Returns Request-AD.ps1 with every open AD request of the version and records the download' {
        $script = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            Get-SqlWizardPrerequisiteRequestScript -Context $Data.AdMember -Id $Data.RequestIds.SpnRequest
        }
        $script.FileName | Should -BeExactly 'Request-AD.ps1'
        $script.Content | Should -Match "Write-Output 'gmsa'"
        $script.Content | Should -Match "Write-Output 'spn'"
        $script.Content | Should -Not -Match "Write-Output 'old'"

        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            foreach ($name in 'GmsaRequest', 'SpnRequest') {
                (Get-SqlWizardPrerequisiteRequest -Context $Data.Admin -Id $Data.RequestIds[$name]).Events[-1].Message | Should -BeExactly 'Request-AD.ps1 downloaded by adteam1'
            }
            @((Get-SqlWizardPrerequisiteRequest -Context $Data.Admin -Id $Data.RequestIds.DoneRequest).Events).Count | Should -Be 0
        }
    }

    It 'Returns only a done request itself' {
        $script = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            Get-SqlWizardPrerequisiteRequestScript -Context $Data.AdMember -Id $Data.RequestIds.DoneRequest
        }
        $script.Content | Should -Match "Write-Output 'old'"
        $script.Content | Should -Not -Match "Write-Output 'gmsa'"
    }

    It 'Refuses requests without commands and requests the caller does not see' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { Get-SqlWizardPrerequisiteRequestScript -Context $Data.NetworkMember -Id $Data.RequestIds.IpRequest } | Should -Throw -ExpectedMessage '*have no commands*'
            { Get-SqlWizardPrerequisiteRequestScript -Context $Data.NetworkMember -Id $Data.RequestIds.GmsaRequest } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }
}
