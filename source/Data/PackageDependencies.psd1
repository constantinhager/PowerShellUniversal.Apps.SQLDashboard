@{
    # Modules the run host needs to run a generated package (plan P8, P13).
    # MinimumVersion: the run host uses its newest installed version, at least this tested one.
    # RequiredVersion: exactly this version; Pester stays pinned because its majors break test files.
    dbatools    = @{ MinimumVersion = '2.9.3' }
    Pester      = @{ RequiredVersion = '6.3.0' }
    PSFramework = @{ MinimumVersion = '1.15.479' }
}
