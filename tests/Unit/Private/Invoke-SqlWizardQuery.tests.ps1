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
Describe 'Invoke-SqlWizardQuery' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeEach {
        $script:path = Join-Path -Path $TestDrive -ChildPath "$([guid]::NewGuid()).db"
    }

    It 'Stores a hostile string as data, not as SQL' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $script:path } -ScriptBlock {
            param ($Path)

            $connection = Open-SqlWizardConnection -DatabasePath $Path
            try {
                $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'CREATE TABLE T (Value TEXT);'
                $hostile = "x'); DROP TABLE T; --"

                Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'INSERT INTO T (Value) VALUES ($Value);' -Parameter @{ Value = $hostile } | Should -Be 1
                Invoke-SqlWizardQuery -Connection $connection -As Scalar -CommandText 'SELECT Value FROM T;' | Should -Be $hostile
            }
            finally {
                $connection.Dispose()
            }
        }
    }

    It 'Passes $null as SQL NULL and returns SQL NULL as $null' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $script:path } -ScriptBlock {
            param ($Path)

            $connection = Open-SqlWizardConnection -DatabasePath $Path
            try {
                Invoke-SqlWizardQuery -Connection $connection -As Scalar -CommandText 'SELECT $Value IS NULL;' -Parameter @{ Value = $null } | Should -Be 1
                (Invoke-SqlWizardQuery -Connection $connection -CommandText 'SELECT NULL AS Value;').Value | Should -BeNullOrEmpty
            }
            finally {
                $connection.Dispose()
            }
        }
    }

    It 'Returns one object per row with the column names as properties' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $script:path } -ScriptBlock {
            param ($Path)

            $connection = Open-SqlWizardConnection -DatabasePath $Path
            try {
                $rows = @(Invoke-SqlWizardQuery -Connection $connection -CommandText "SELECT 1 AS Number, 'x' AS Text UNION ALL SELECT 2, 'y';")

                $rows | Should -HaveCount 2
                $rows[1].Number | Should -Be 2
                $rows[1].Text | Should -Be 'y'
            }
            finally {
                $connection.Dispose()
            }
        }
    }

    It 'Rejects a parameter name that is not an identifier' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $script:path } -ScriptBlock {
            param ($Path)

            $connection = Open-SqlWizardConnection -DatabasePath $Path
            try {
                { Invoke-SqlWizardQuery -Connection $connection -As Scalar -CommandText 'SELECT 1;' -Parameter @{ 'a b' = 1 } } | Should -Throw '*Invalid SQL parameter name*'
            }
            finally {
                $connection.Dispose()
            }
        }
    }
}
