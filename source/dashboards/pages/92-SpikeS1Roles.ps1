New-UDPage -Name 'Spike S1 Roles' -Url '/spike-s1-roles' -Content {
    New-UDTypography -Text 'Spike S1 test 3: create and remove a PSU role from the app' -Variant 'h5'
    New-UDTypography -Text 'Caller uses no parameters: PSU runs the call with the signed-in user''s rights (Strict model). Integrated needs the Permissive or Integrated model. App token reads the secret variable SqlWizardAppToken.'

    New-UDSelect -Id 'roleMode' -Label 'Connection' -DefaultValue 'Caller' -Option {
        New-UDSelectOption -Name 'Caller (no token)' -Value 'Caller'
        New-UDSelectOption -Name 'Integrated' -Value 'Integrated'
        New-UDSelectOption -Name 'App token' -Value 'AppToken'
    }

    New-UDButton -Text 'Create, find, and remove test role' -OnClick {
        $mode = (Get-UDElement -Id 'roleMode').value
        $roleName = 'SpikeS1-TestRole'
        $log = [System.Collections.Generic.List[string]]::new()
        $log.Add("Mode: $mode; user: $User; user roles: $($Roles -join ', ')")

        try {
            $connection = switch ($mode) {
                'AppToken' {
                    if (-not $Secret:SqlWizardAppToken) {
                        throw 'The secret variable SqlWizardAppToken is not available in this environment.'
                    }
                    @{ ComputerName = 'http://localhost:5000'; AppToken = $Secret:SqlWizardAppToken }
                }
                'Integrated' {
                    @{ Integrated = $true }
                }
                default {
                    @{}
                }
            }

            $leftover = Get-PSURole @connection -Name $roleName -ErrorAction SilentlyContinue
            if ($leftover) {
                Remove-PSURole @connection -Id $leftover.Id
                $log.Add('Removed a leftover test role from an earlier run.')
            }

            $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
            # Maps to the builtin Users group SID; the role exists only for seconds.
            $newRoleParameters = @{
                Name        = $roleName
                Description = 'Spike S1 test role; removed at once.'
                ClaimType   = 'http://schemas.microsoft.com/ws/2008/06/identity/claims/groupsid'
                ClaimValue  = 'S-1-5-32-545'
            }
            $null = New-PSURole @connection @newRoleParameters
            $created = Get-PSURole @connection -Name $roleName
            $log.Add("Created: $($created.Name), Id $($created.Id), claim $($created.ClaimType) = $($created.ClaimValue), $($stopwatch.ElapsedMilliseconds) ms")

            Remove-PSURole @connection -Id $created.Id
            $stillThere = Get-PSURole @connection -Name $roleName -ErrorAction SilentlyContinue
            $log.Add("Removed. Still found afterwards: $([bool]$stillThere)")
        }
        catch {
            $log.Add("ERROR: $($_.Exception.GetType().FullName): $($_.Exception.Message)")
        }

        $Session:SpikeRoleLog = $log -join [System.Environment]::NewLine
        Sync-UDElement -Id 'spikeRoleLog'
    }

    New-UDDynamic -Id 'spikeRoleLog' -Content {
        if ($Session:SpikeRoleLog) {
            New-UDElement -Tag 'pre' -Content { $Session:SpikeRoleLog }
        }
    }
}
