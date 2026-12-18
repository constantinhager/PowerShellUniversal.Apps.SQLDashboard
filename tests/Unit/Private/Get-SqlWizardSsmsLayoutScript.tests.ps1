BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardSsmsLayoutScript' -Tag 'Unit' {
    BeforeAll {
        $script:text = InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            Get-SqlWizardSsmsLayoutScript -Path "\\fs\media\O'Brien SSMS" -RequiredVersion '22.13.2' -CustomerName 'contoso'
        }
    }

    It 'Writes a script that parses and is plain ASCII' {
        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseInput($script:text, [ref]$tokens, [ref]$parseErrors)
        $parseErrors | Should -BeNullOrEmpty
        $script:text | Should -Not -Match '[^\x09\x0A\x0D\x20-\x7E]'
        $parameters = @{}
        foreach ($parameter in $ast.ParamBlock.Parameters) {
            $parameters[$parameter.Name.VariablePath.UserPath] = $parameter.DefaultValue.SafeGetValue()
        }
        $parameters['Path'] | Should -Be "\\fs\media\O'Brien SSMS"
        $parameters['RequiredVersion'] | Should -Be '22.13.2'
        $parameters['BootstrapperUri'] | Should -Be 'https://aka.ms/ssms/22/release/vs_SSMS.exe'
    }

    It 'Checks the Microsoft signature and the layout version' {
        $script:text | Should -Match 'Get-AuthenticodeSignature'
        $script:text | Should -Match "--layout"
        $script:text | Should -Match 'ChannelManifest\.json'
    }
}
