BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Set-SqlWizardDataFolderAcl' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:expected = @(
            [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
            'S-1-5-32-544'
            'S-1-5-18'
        ) | Sort-Object -Unique
        $script:getRules = {
            param ($Folder)
            $acl = [System.IO.FileSystemAclExtensions]::GetAccessControl([System.IO.DirectoryInfo]::new($Folder))
            [pscustomobject]@{
                Protected = $acl.AreAccessRulesProtected
                Rules     = @($acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier]))
            }
        }
    }

    It 'Creates the folder and leaves only the process account, administrators, and SYSTEM' {
        $folder = Join-Path -Path $TestDrive -ChildPath 'data\backups'

        $result = InModuleScope -ModuleName $script:moduleName -Parameters @{ Folder = $folder } -ScriptBlock {
            param ($Folder)
            Set-SqlWizardDataFolderAcl -Path $Folder
        }

        $result.Changed | Should -BeTrue
        $acl = & $script:getRules $folder
        $acl.Protected | Should -BeTrue
        @($acl.Rules.IdentityReference.Value | Sort-Object) | Should -Be $script:expected
        $acl.Rules | ForEach-Object -Process {
            $_.FileSystemRights | Should -Be ([System.Security.AccessControl.FileSystemRights]::FullControl)
            $_.InheritanceFlags | Should -Be ([System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit')
            $_.IsInherited | Should -BeFalse
        }
    }

    It 'Leaves a folder alone whose ACL already matches' {
        $folder = Join-Path -Path $TestDrive -ChildPath 'twice'

        $results = InModuleScope -ModuleName $script:moduleName -Parameters @{ Folder = $folder } -ScriptBlock {
            param ($Folder)
            Set-SqlWizardDataFolderAcl -Path $Folder
            Set-SqlWizardDataFolderAcl -Path $Folder
        }

        $results.Changed | Should -Be @($true, $false)
    }

    It 'Handles the same folder given twice once' {
        $folder = Join-Path -Path $TestDrive -ChildPath 'same'

        $result = InModuleScope -ModuleName $script:moduleName -Parameters @{ Folder = $folder } -ScriptBlock {
            param ($Folder)
            Set-SqlWizardDataFolderAcl -Path $Folder, "$Folder\"
        }

        @($result).Count | Should -Be 1
    }

    It 'Changes nothing with -WhatIf' {
        $folder = Join-Path -Path $TestDrive -ChildPath 'whatif'

        $result = InModuleScope -ModuleName $script:moduleName -Parameters @{ Folder = $folder } -ScriptBlock {
            param ($Folder)
            Set-SqlWizardDataFolderAcl -Path $Folder -WhatIf
        }

        $result | Should -BeNullOrEmpty
        $folder | Should -Not -Exist
    }
}
