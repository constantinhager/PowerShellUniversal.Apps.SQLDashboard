BeforeDiscovery {
    $script:packageEntryCases = @(
        @{ Entry = '.universal/dashboards.ps1' }
        @{ Entry = '.universal/environments.ps1' }
        @{ Entry = '.universal/roles.ps1' }
        @{ Entry = '.universal/scripts.ps1' }
        @{ Entry = '.universal/schedules.ps1' }
        @{ Entry = 'lib/e_sqlite3.dll' }
    )
}

BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    $script:builtModule = Get-Module -Name $script:moduleName -ListAvailable |
        Sort-Object -Property Version -Descending |
            Select-Object -First 1

    $manifest = Import-PowerShellDataFile -LiteralPath $script:builtModule.Path
    $packageVersion = $manifest.ModuleVersion
    if ($manifest.PrivateData.PSData.Prerelease) {
        $packageVersion = '{0}-{1}' -f $packageVersion, $manifest.PrivateData.PSData.Prerelease
    }

    # The build task cleans the output folder, so a package exists only after the pack task.
    $outputFolder = Join-Path -Path $PSScriptRoot -ChildPath '..\..\output'
    $script:packagePath = Join-Path -Path $outputFolder -ChildPath ('{0}.{1}.nupkg' -f $script:moduleName, $packageVersion)
    $script:skipReason = 'no package for {0} in output; run the pack task' -f $packageVersion

    $script:packageEntries = @()
    if (Test-Path -LiteralPath $script:packagePath) {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $archive = [System.IO.Compression.ZipFile]::OpenRead($script:packagePath)
        try {
            $script:packageEntries = @(
                foreach ($entry in $archive.Entries) {
                    [System.Uri]::UnescapeDataString($entry.FullName)
                }
            )
        }
        finally {
            $archive.Dispose()
        }
    }
}

Describe 'NuGet package of the module' -Tag 'Package' {
    It 'Contains <Entry>' -ForEach $script:packageEntryCases {
        if (-not $script:packageEntries) {
            Set-ItResult -Skipped -Because $script:skipReason
            return
        }

        $script:packageEntries | Should -Contain $Entry
    }

    It 'Holds every file of the built module' {
        if (-not $script:packageEntries) {
            Set-ItResult -Skipped -Because $script:skipReason
            return
        }

        $moduleBase = $script:builtModule.ModuleBase
        $moduleFiles = foreach ($file in Get-ChildItem -LiteralPath $moduleBase -Recurse -File -Force) {
            $file.FullName.Substring($moduleBase.Length + 1).Replace('\', '/')
        }

        # NuGet adds its own metadata; everything else must be a module file.
        $contentEntries = $script:packageEntries | Where-Object -FilterScript {
            $_ -notmatch '^(_rels/|package/|\[Content_Types\]\.xml$|[^/]+\.nuspec$)'
        }

        Compare-Object -ReferenceObject @($moduleFiles) -DifferenceObject @($contentEntries) | Should -BeNullOrEmpty
    }
}
