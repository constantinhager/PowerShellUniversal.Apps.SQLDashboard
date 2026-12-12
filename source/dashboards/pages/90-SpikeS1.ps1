New-UDPage -Name 'Spike S1' -Url '/spike-s1' -Content {
    New-UDTypography -Text 'Spike S1: SQLite in the PowerShell 7 environment' -Variant 'h5'

    New-UDButton -Text 'Run SQLite test' -OnClick {
        try {
            $Session:SpikeSqliteResult = Test-SqlWizardSqlite | Format-List | Out-String -Width 300
        }
        catch {
            $Session:SpikeSqliteResult = $_ | Format-List -Force | Out-String -Width 300
        }

        Sync-UDElement -Id 'spikeSqliteResult'
    }

    New-UDDynamic -Id 'spikeSqliteResult' -Content {
        if ($Session:SpikeSqliteResult) {
            New-UDElement -Tag 'pre' -Content { $Session:SpikeSqliteResult }
        }
    }
}
