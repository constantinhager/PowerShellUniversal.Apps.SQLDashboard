BeforeDiscovery {
    $pageFolder = Join-Path -Path $PSScriptRoot -ChildPath '..\..\source\dashboards\pages'
    $script:appFileCases = @(
        @{ RelativePath = '.universal/dashboards.ps1' }
        @{ RelativePath = '.universal/environments.ps1' }
        @{ RelativePath = '.universal/roles.ps1' }
        @{ RelativePath = '.universal/scripts.ps1' }
        @{ RelativePath = '.universal/schedules.ps1' }
        @{ RelativePath = 'dashboards/App.ps1' }
        foreach ($page in Get-ChildItem -Path $pageFolder -Filter '*.ps1' -File) {
            @{ RelativePath = "dashboards/pages/$($page.Name)" }
        }
    )

    $script:copiedFolderCases = @(
        @{ Folder = 'Data' }
        @{ Folder = 'lib' }
        @{ Folder = 'PackageTemplate' }
    )
}

BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    $script:builtModule = Get-Module -Name $script:moduleName -ListAvailable |
        Sort-Object -Property Version -Descending |
            Select-Object -First 1

    $script:moduleBase = $script:builtModule.ModuleBase
}

Describe 'PowerShell Universal app files in the built module' -Tag 'UniversalApp' {
    It 'Finds the built module' {
        $script:builtModule | Should -Not -BeNullOrEmpty
    }

    It 'Contains <RelativePath>' -ForEach $script:appFileCases {
        Join-Path -Path $script:moduleBase -ChildPath $RelativePath | Should -Exist
    }

    It 'Contains the <Folder> folder' -ForEach $script:copiedFolderCases {
        Join-Path -Path $script:moduleBase -ChildPath $Folder | Should -Exist
    }

    It 'Parses <RelativePath> without errors' -ForEach $script:appFileCases {
        $parseErrors = $null
        $path = Join-Path -Path $script:moduleBase -ChildPath $RelativePath
        $null = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref] $null, [ref] $parseErrors)

        $parseErrors | Should -BeNullOrEmpty
    }

    It 'Registers the app with a command the module exports' {
        $path = Join-Path -Path $script:moduleBase -ChildPath '.universal/dashboards.ps1'
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref] $null, [ref] $null)

        $commandPair = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.HashtableAst] }, $true).KeyValuePairs |
            Where-Object -FilterScript { $_.Item1.Value -eq 'Command' }
        $commandName = $commandPair.Item2.PipelineElements[0].Expression.Value

        $commandName | Should -Be 'New-UDSQLDashboardApp'
        $script:builtModule.ExportedFunctions.Keys | Should -Contain $commandName
    }

    It 'Imports PSFramework itself instead of through RequiredModules' {
        # RequiredModules load before prefix.ps1 can supply System.Data.SqlClient, which the PSU PowerShell 7 host lacks and PSFramework needs.
        $manifest = Import-PowerShellDataFile -LiteralPath (Join-Path -Path $script:moduleBase -ChildPath "$script:moduleName.psd1")
        $dependencies = Import-PowerShellDataFile -LiteralPath (Join-Path -Path $script:moduleBase -ChildPath 'Data\AppDependencies.psd1')

        $manifest.RequiredModules | Should -BeNullOrEmpty
        $dependencies.PSFramework.MinimumVersion | Should -Not -BeNullOrEmpty
        Join-Path -Path $script:moduleBase -ChildPath 'lib\System.Data.SqlClient.dll' | Should -Exist
    }
}
