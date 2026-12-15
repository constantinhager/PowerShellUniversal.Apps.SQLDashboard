# Third-party notices

The module bundles these libraries unchanged from their NuGet packages. The
SQLite assemblies are the same versions, and byte-identical to the copies,
that PowerShell Universal 2027.1.1 ships. `System.Data.SqlClient.dll` is
byte-identical to the copy PowerShell 7.6 ships; the module loads it only
when the host has none, because PSFramework needs it and the PowerShell 7 host
of PowerShell Universal does not ship it.

| File | Package | Version | License |
| --- | --- | --- | --- |
| `Microsoft.Data.Sqlite.dll` | [Microsoft.Data.Sqlite.Core](https://www.nuget.org/packages/Microsoft.Data.Sqlite.Core/10.0.10) (`lib/net8.0`) | 10.0.10 | MIT |
| `SQLitePCLRaw.core.dll` | [SQLitePCLRaw.core](https://www.nuget.org/packages/SQLitePCLRaw.core/2.1.11) (`lib/netstandard2.0`) | 2.1.11 | Apache-2.0 |
| `SQLitePCLRaw.batteries_v2.dll` | [SQLitePCLRaw.bundle_e_sqlite3](https://www.nuget.org/packages/SQLitePCLRaw.bundle_e_sqlite3/2.1.11) (`lib/netstandard2.0`) | 2.1.11 | Apache-2.0 |
| `SQLitePCLRaw.provider.e_sqlite3.dll` | [SQLitePCLRaw.provider.e_sqlite3](https://www.nuget.org/packages/SQLitePCLRaw.provider.e_sqlite3/2.1.11) (`lib/net6.0`) | 2.1.11 | Apache-2.0 |
| `e_sqlite3.dll` | [SQLitePCLRaw.lib.e_sqlite3](https://www.nuget.org/packages/SQLitePCLRaw.lib.e_sqlite3/2.1.11) (`runtimes/win-x64/native`) | 2.1.11 | Apache-2.0; SQLite itself is public domain |
| `System.Data.SqlClient.dll` | [System.Data.SqlClient](https://www.nuget.org/packages/System.Data.SqlClient/4.9.1) (`runtimes/win/lib/net8.0`) | 4.9.1 | MIT |

`e_sqlite3.dll` is the Windows x64 build only. The module supports Windows
x64 PSU hosts.
