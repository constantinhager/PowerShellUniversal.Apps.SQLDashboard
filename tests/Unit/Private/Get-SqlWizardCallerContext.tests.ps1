BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardCallerContext' -Tag 'Unit' {
    It 'Builds the context from the caller''s $User and $Roles' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $User = 'alice'
            $Roles = @('SqlWizard-User', 'Contoso-Author', '')

            $context = Get-SqlWizardCallerContext -SessionState $ExecutionContext.SessionState

            $context.UserName | Should -BeExactly 'alice'
            $context.Roles | Should -Be @('SqlWizard-User', 'Contoso-Author')
            $context.IsAdministrator | Should -BeFalse
            $context.DatabasePath | Should -Be (Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path')
        }
    }

    It 'Recognizes an administrator' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $User = 'admin'
            $Roles = 'Administrator'

            (Get-SqlWizardCallerContext -SessionState $ExecutionContext.SessionState).IsAdministrator | Should -BeTrue
        }
    }

    It 'Refuses a caller without a signed-in user' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            & {
                $User = ''
                { Get-SqlWizardCallerContext -SessionState $ExecutionContext.SessionState } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
            }
        }
    }
}
