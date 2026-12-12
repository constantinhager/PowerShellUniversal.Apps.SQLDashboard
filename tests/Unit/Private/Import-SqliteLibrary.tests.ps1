BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The bundled native library is the Windows x64 build.
Describe 'Import-SqliteLibrary' -Tag 'Unit' -Skip:(-not $IsWindows) {
    It 'Loads Microsoft.Data.Sqlite from the module lib folder' {
        InModuleScope -ModuleName $script:moduleName {
            Import-SqliteLibrary

            $assembly = [System.AppDomain]::CurrentDomain.GetAssemblies() |
                Where-Object -FilterScript { $_.GetName().Name -eq 'Microsoft.Data.Sqlite' } |
                Select-Object -First 1

            $assembly.GetName().Version | Should -Be ([version]'10.0.10.0')
        }
    }

    It 'Does nothing on a second call' {
        InModuleScope -ModuleName $script:moduleName {
            { Import-SqliteLibrary; Import-SqliteLibrary } | Should -Not -Throw
        }
    }
}
