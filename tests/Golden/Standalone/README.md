# SQL Server install package: Golden-Standalone version 1

Customer: Contoso

SQL Server 2022, topology Standalone, 2 node(s):

- SQLPAY01
- SQLPAY02

Required modules on the run host:

- PSFramework 1.15.479 or later; the newest installed version is used
- Pester 6.3.0 exactly
- dbatools 2.9.3 or later; the newest installed version is used

To install, extract the package on the run host and run in PowerShell 7.4 or later:

    .\Install-SqlServer.ps1 -WhatIf
    .\Install-SqlServer.ps1

The package holds no secrets: accounts and keys are referenced by secret name only.
manifest.json lists every file with its SHA-256; the content hash identifies the package.
