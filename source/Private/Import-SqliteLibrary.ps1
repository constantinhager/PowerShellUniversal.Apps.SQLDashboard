function Import-SqliteLibrary {
    <#
    .SYNOPSIS
        Loads the bundled Microsoft.Data.Sqlite library into the current process.

    .DESCRIPTION
        Loads the native e_sqlite3.dll and the managed SQLitePCLRaw and
        Microsoft.Data.Sqlite assemblies from the module's lib folder, then
        initializes the SQLitePCLRaw provider. A second call does nothing. If
        another copy of an assembly with a different version is already loaded
        in the process, the function stops with an error naming both versions.

    .EXAMPLE
        Import-SqliteLibrary

        Loads the library so that Microsoft.Data.Sqlite.SqliteConnection can be used.

    .OUTPUTS
        None
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param ()

    if ($script:sqliteLibraryLoaded) {
        return
    }

    $libraryPath = Join-Path -Path $MyInvocation.MyCommand.Module.ModuleBase -ChildPath 'lib'

    # Load the native library by full path, so the provider's DllImport of e_sqlite3 finds it.
    $null = [System.Runtime.InteropServices.NativeLibrary]::Load((Join-Path -Path $libraryPath -ChildPath 'e_sqlite3.dll'))

    $assemblyNames = @(
        'SQLitePCLRaw.core'
        'SQLitePCLRaw.provider.e_sqlite3'
        'SQLitePCLRaw.batteries_v2'
        'Microsoft.Data.Sqlite'
    )

    foreach ($assemblyName in $assemblyNames) {
        $assemblyPath = Join-Path -Path $libraryPath -ChildPath "$assemblyName.dll"
        $expectedVersion = [System.Reflection.AssemblyName]::GetAssemblyName($assemblyPath).Version

        $loadedAssembly = [System.AppDomain]::CurrentDomain.GetAssemblies() |
            Where-Object -FilterScript { $_.GetName().Name -eq $assemblyName } |
            Select-Object -First 1

        if ($loadedAssembly) {
            $loadedVersion = $loadedAssembly.GetName().Version
            if ($loadedVersion -ne $expectedVersion) {
                throw "$assemblyName $loadedVersion is already loaded from '$($loadedAssembly.Location)'; the module needs version $expectedVersion."
            }

            continue
        }

        $null = [System.Reflection.Assembly]::LoadFrom($assemblyPath)
    }

    [SQLitePCL.Batteries_V2]::Init()
    $script:sqliteLibraryLoaded = $true
}
