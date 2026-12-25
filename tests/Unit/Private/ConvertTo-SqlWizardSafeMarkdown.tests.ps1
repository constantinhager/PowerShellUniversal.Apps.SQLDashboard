BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'ConvertTo-SqlWizardSafeMarkdown' -Tag 'Unit' {
    It 'Escapes HTML, keeps image text only, and drops script links, leaving code as written' {
        $markdown = "# Title`n<script>alert(1)</script> ![logo](https://example.com/x.png) [click](javascript:alert(1)) [ok](https://example.com)`n`nUse ``Test-SqlStep<Name>``.`n``````n<b>kept</b>`n``````"

        $safe = InModuleScope -ModuleName $script:moduleName -Parameters @{ Markdown = $markdown } -ScriptBlock {
            param ($Markdown)
            ConvertTo-SqlWizardSafeMarkdown -Markdown $Markdown
        }

        $safe | Should -BeExactly "# Title`n&lt;script>alert(1)&lt;/script> logo [click]() [ok](https://example.com)`n`nUse ``Test-SqlStep<Name>``.`n``````n<b>kept</b>`n``````"
    }

    It 'Returns an empty string for empty text' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            ConvertTo-SqlWizardSafeMarkdown -Markdown '' | Should -BeExactly ''
        }
    }
}
