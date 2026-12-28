BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Remove-SqlWizardAppToolArchive' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:originalTools = Get-PSFConfigValue -FullName 'SqlInstallWizard.ToolArchive.Path'
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-remove-archive.db')
        $script:tools = Join-Path -Path $TestDrive -ChildPath 'tools'
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
        Set-PSFConfig -FullName 'SqlInstallWizard.ToolArchive.Path' -Value $script:tools
        $script:own = Join-Path -Path $script:tools -ChildPath "customers\$($script:data.ContosoId)\WhoIsActive.zip"
        $script:msp = Join-Path -Path $script:tools -ChildPath 'WhoIsActive.zip'
    }

    AfterAll {
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        Set-PSFConfig -FullName 'SqlInstallWizard.ToolArchive.Path' -Value $script:originalTools
    }

    BeforeEach {
        $null = New-Item -Path (Split-Path -Path $script:own -Parent) -ItemType Directory -Force
        Set-Content -LiteralPath $script:own -Value 'own' -NoNewline
        Set-Content -LiteralPath $script:msp -Value 'msp' -NoNewline
    }

    It 'Removes the customer''s own archive and keeps the MSP''s' {
        $User = 'admin'
        $Roles = @('Administrator')

        Remove-SqlWizardAppToolArchive -CustomerId $script:data.ContosoId -Name WhoIsActive -Confirm:$false

        Test-Path -LiteralPath $script:own | Should -BeFalse
        Test-Path -LiteralPath $script:msp | Should -BeTrue
    }

    It 'Refuses a tool the customer keeps no archive of' {
        $User = 'admin'
        $Roles = @('Administrator')

        { Remove-SqlWizardAppToolArchive -CustomerId $script:data.ContosoId -Name FirstResponderKit -Confirm:$false } | Should -Throw -ExpectedMessage 'Contoso keeps no own archive of First Responder Kit.'
    }

    It 'Refuses a caller who may not edit the customer''s software and keeps the file' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        { Remove-SqlWizardAppToolArchive -CustomerId $script:data.ContosoId -Name WhoIsActive -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        Test-Path -LiteralPath $script:own | Should -BeTrue
    }
}
