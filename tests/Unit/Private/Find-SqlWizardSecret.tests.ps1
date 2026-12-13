BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Find-SqlWizardSecret' -Tag 'Unit' {
    BeforeEach {
        $script:root = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $null = New-Item -Path $script:root -ItemType Directory
    }

    It 'Finds <Rule> without returning the secret' -ForEach @(
        @{ Rule = 'PrivateKey'; Text = '-----BEGIN RSA PRIVATE KEY-----' }
        @{ Rule = 'PasswordAssignment'; Text = "`$password = 'Sup3rSecret!'" }
        @{ Rule = 'PasswordAssignment'; Text = 'Password: "Sup3rSecret!"' }
        @{ Rule = 'ConnectionStringPassword'; Text = 'Server=sql1;User Id=sa;Password=Sup3rSecret!;' }
        @{ Rule = 'AzureStorageKey'; Text = "AccountKey=$('A' * 86)==" }
        @{ Rule = 'AwsAccessKey'; Text = 'AKIAABCDEFGHIJKLMNOP' }
        @{ Rule = 'GitHubToken'; Text = "ghp_$('a1' * 18)" }
        @{ Rule = 'JsonWebToken'; Text = 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U' }
        @{ Rule = 'PlainTextSecureString'; Text = "ConvertTo-SecureString -String 'x' -AsPlainText -Force" }
    ) {
        [System.IO.File]::WriteAllText((Join-Path -Path $script:root -ChildPath 'Steps.ps1'), "# first line`r`n$Text`r`n")

        $findings = @(InModuleScope -ModuleName $script:moduleName -Parameters @{ Root = $script:root } -ScriptBlock {
                param ($Root)
                Find-SqlWizardSecret -Path $Root
            })

        $findings.Rule | Should -Contain $Rule
        $finding = $findings | Where-Object -FilterScript { $_.Rule -eq $Rule } | Select-Object -First 1
        $finding.File | Should -BeExactly 'Steps.ps1'
        $finding.Line | Should -Be 2
        ($finding.PSObject.Properties.Value -join ' ') | Should -Not -Match ([regex]::Escape($Text))
    }

    It 'Accepts secret references and ordinary settings' {
        $text = @'
@{
    saSecretName = 'SqlSaPassword'
    productKeySecret = 'SqlProductKey'
    engineAccount = @{ name = 'CONTOSO\sqldev01$'; secretName = 'SqlEnginePassword'; type = 'DomainUser' }
    mediaPath = '\\fileserver\media\SQL2022'
    authenticationMode = 'Mixed'
}
'@
        [System.IO.File]::WriteAllText((Join-Path -Path $script:root -ChildPath 'Node.psd1'), $text)

        $findings = InModuleScope -ModuleName $script:moduleName -Parameters @{ Root = $script:root } -ScriptBlock {
            param ($Root)
            Find-SqlWizardSecret -Path $Root
        }

        $findings | Should -BeNullOrEmpty
    }

    It 'Skips binary files' {
        [System.IO.File]::WriteAllBytes((Join-Path -Path $script:root -ChildPath 'tool.dll'), [byte[]](@(0) + [System.Text.Encoding]::ASCII.GetBytes('AKIAABCDEFGHIJKLMNOP')))

        $findings = InModuleScope -ModuleName $script:moduleName -Parameters @{ Root = $script:root } -ScriptBlock {
            param ($Root)
            Find-SqlWizardSecret -Path $Root
        }

        $findings | Should -BeNullOrEmpty
    }
}
