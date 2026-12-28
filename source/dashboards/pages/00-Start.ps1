New-UDPage -Name 'Start' -Url '/' -Content {
    # Requests for owner teams (phase 2 WP15, mockup 7-3): open requests per definition and team.
    # A member of only an owner team role sees just this card, with the way to Customer > Requests.
    $requestCustomers = @(try { Get-SqlWizardAppRequestCustomer } catch { })
    $ownerTeamOnly = $requestCustomers.Count -gt 0 -and @(Get-SqlWizardAppCustomer).Count -eq 0
    $requestSummary = {
        param ([bool]$TeamView)
        $live = @(foreach ($requestCustomer in $requestCustomers) {
                Get-SqlWizardAppPrerequisiteRequest -CustomerId $requestCustomer.Id -Status All | Where-Object -Property Status -CNE 'Cancelled'
            })
        $groups = @($live | Group-Object -Property DefinitionId, TeamName | ForEach-Object -Process {
                $openRequests = @($_.Group | Where-Object -Property Open)
                if ($openRequests.Count -eq 0) {
                    return
                }
                $current = ($_.Group | Measure-Object -Property Version -Maximum).Maximum
                [pscustomobject]@{
                    First    = $openRequests[0]
                    Version  = $current
                    Current  = @($_.Group | Where-Object -Property Version -EQ $current)
                    Oldest   = ($openRequests | Sort-Object -Property CreatedAt | Select-Object -First 1).CreatedAt
                    Open     = $openRequests.Count
                }
            } | Sort-Object -Property Oldest)
        if ($groups.Count -eq 0) {
            if ($TeamView) {
                New-UDCard -Content {
                    New-UDTypography -Text "Requests for the $(@($requestCustomers.TeamNames | Sort-Object -Unique) -join ' and ') team" -Variant 'h5'
                    New-UDAlert -Severity 'success' -Text 'No open request. Done and cancelled requests are under Customer > Requests.'
                }
            }
            return
        }
        $current = @($groups.Current)
        $tiles = [ordered]@{
            'open requests' = @($current | Where-Object -Property Open).Count
            'attested'      = @($current | Where-Object -Property Status -CEQ 'Attested').Count
            'check failed'  = @($current | Where-Object -Property Status -CEQ 'CheckFailed').Count
        }
        $tones = @{
            Created     = @{ backgroundColor = '#eef6ff'; color = '#1d4ed8'; border = '1px solid #a9c5f5' }
            Sent        = @{ backgroundColor = '#eef6ff'; color = '#1d4ed8'; border = '1px solid #a9c5f5' }
            Checking    = @{ backgroundColor = '#eef6ff'; color = '#1d4ed8'; border = '1px solid #a9c5f5' }
            CheckFailed = @{ backgroundColor = '#fdecec'; color = '#b91c1c'; border = '1px solid #f3b4b4' }
            Attested    = @{ backgroundColor = '#fff7e6'; color = '#92400e'; border = '1px solid #f5c97a' }
            Verified    = @{ backgroundColor = '#ecfdf3'; color = '#166534'; border = '1px solid #9fdcb5' }
        }
        New-UDCard -Style @{ marginTop = '16px' } -Content {
            New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'center' -Children {
                New-UDTypography -Text $(if ($TeamView) { "Requests for the $(@($requestCustomers.TeamNames | Sort-Object -Unique) -join ' and ') team" } else { 'Requests for owner teams' }) -Variant 'h5'
                New-UDButton -Text 'Open Requests' -Variant 'text' -OnClick { Invoke-UDRedirect -Url '/requests' }
            }
            New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; gap = '12px'; margin = '12px 0' } } -Content {
                foreach ($tile in $tiles.Keys) {
                    New-UDElement -Tag 'div' -Attributes @{ style = @{ border = '1px solid #e5e7eb'; borderRadius = '6px'; padding = '10px 16px'; minWidth = '110px' } } -Content {
                        New-UDElement -Tag 'div' -Attributes @{ style = @{ fontSize = '22px'; fontWeight = '600'; color = $(if ($tile -eq 'check failed' -and $tiles[$tile] -gt 0) { '#b91c1c' } else { '#1f3a5f' }) } } -Content { [string]$tiles[$tile] }
                        New-UDElement -Tag 'div' -Attributes @{ style = @{ fontSize = '13px'; color = '#475569' } } -Content { $tile }
                    }
                }
            }
            $cellStyle = @{ padding = '8px'; borderBottom = '1px solid #eceef1'; textAlign = 'left'; verticalAlign = 'middle' }
            $headStyle = @{ padding = '8px'; borderBottom = '1px solid #eceef1'; textAlign = 'left'; color = '#1f3a5f'; fontWeight = 600; background = '#fafbfc' }
            New-UDElement -Tag 'table' -Attributes @{ style = @{ borderCollapse = 'collapse'; width = '100%'; fontSize = '14px' } } -Content {
                New-UDElement -Tag 'tr' -Content {
                    foreach ($heading in 'Definition', 'Version', 'Team', 'Requests', 'Oldest open', '') {
                        New-UDElement -Tag 'th' -Attributes @{ style = $headStyle } -Content { $heading }
                    }
                }
                foreach ($group in $groups) {
                    $groupDefinitionId = $group.First.DefinitionId
                    $days = [int][Math]::Floor(([datetime]::UtcNow - $group.Oldest.ToUniversalTime()).TotalDays)
                    New-UDElement -Tag 'tr' -Content {
                        New-UDElement -Tag 'td' -Attributes @{ style = $cellStyle } -Content {
                            New-UDElement -Tag 'b' -Content { $group.First.DefinitionName }
                            New-UDElement -Tag 'span' -Attributes @{ style = @{ color = '#6b7280'; marginLeft = '6px' } } -Content { $group.First.CustomerName }
                        }
                        New-UDElement -Tag 'td' -Attributes @{ style = $cellStyle } -Content { "v$($group.Version)" }
                        New-UDElement -Tag 'td' -Attributes @{ style = $cellStyle } -Content { $group.First.TeamName }
                        New-UDElement -Tag 'td' -Attributes @{ style = $cellStyle } -Content {
                            foreach ($statusGroup in @($group.Current | Group-Object -Property Status | Sort-Object -Property Name -Descending)) {
                                New-UDChip -Label "$($statusGroup.Count) $($statusGroup.Name)" -Size 'small' -Style ($tones[$statusGroup.Name] + @{ marginRight = '6px'; height = '20px' })
                            }
                        }
                        New-UDElement -Tag 'td' -Attributes @{ style = $cellStyle } -Content { $(if ($days -lt 1) { 'today' } elseif ($days -eq 1) { '1 day' } else { "$days days" }) }
                        New-UDElement -Tag 'td' -Attributes @{ style = $cellStyle } -Content {
                            if ($TeamView) {
                                New-UDButton -Text 'Open' -Variant 'text' -Size 'small' -OnClick { Invoke-UDRedirect -Url '/requests' }
                            }
                            else {
                                New-UDButton -Text 'Open step 10' -Variant 'text' -Size 'small' -OnClick {
                                    if (-not $Session:SqlWizardOpenStep) {
                                        $Session:SqlWizardOpenStep = @{}
                                    }
                                    $Session:SqlWizardOpenStep[$groupDefinitionId] = 10
                                    Invoke-UDRedirect -Url "/wizard/$groupDefinitionId"
                                }
                            }
                        }
                    }
                }
            }
            New-UDTypography -Text $(if ($TeamView) { 'Download the script and mark a request done under Customer > Requests. Done requests drop off this card.' } else { 'What the owner teams must do before the packages install. Done requests drop off this card.' }) -Variant 'caption' -Sx @{ color = 'text.secondary'; display = 'block'; marginTop = '8px' }
        }
    }
    if ($ownerTeamOnly) {
        & $requestSummary $true
        return
    }

    # Signing keys that expire within 14 days, for the customer's Admin and Administrator (phase 2 plan P24, mockup 8-4).
    foreach ($expiringKey in @(try { Get-SqlWizardAppSigningKey } catch { })) {
        New-UDAlert -Severity 'warning' -Title "Signing key $($expiringKey.KeyId) of $($expiringKey.CustomerName) / $($expiringKey.LayerName) $($expiringKey.ProfileName) expires in $($expiringKey.DaysLeft) day(s)" -Text "Results it signs are refused after $($expiringKey.ExpiresAt.ToLocalTime().ToString('yyyy-MM-dd')). Rotate it on Customer > Profiles, card Verification of the profile."
    }

    # Nodes that need attention, for the customer's roles and Administrator (phase 2 plan P56, mockup 9-2A).
    foreach ($attentionGroup in @(@(try { Get-SqlWizardAppNodeInventory } catch { }) | Where-Object -Property NeedsAttention | Group-Object -Property CustomerName)) {
        $reasons = @($attentionGroup.Group | Group-Object -Property SsmsFlag | ForEach-Object -Process {
                switch ($_.Name) {
                    'Older' { "$($_.Count) with an SSMS older than the required $($_.Group[0].RequiredSsms)" }
                    'OutOfSupport' { "$($_.Count) with an SSMS out of support" }
                    default { "$($_.Count) not collected" }
                }
            })
        New-UDAlert -Severity 'warning' -Title "$($attentionGroup.Count) node(s) of $($attentionGroup.Name) need attention" -Text "$($reasons -join '; '). Open Customer > Inventory."
    }

    $authorCustomers = @(Get-SqlWizardAppCustomer | Where-Object -FilterScript { $_.Permission -eq 'Author' })

    New-UDCard -Content {
        New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'flex-start' -Children {
            New-UDStack -Direction 'column' -Spacing 0 -Children {
                New-UDTypography -Text 'Install definitions' -Variant 'h5'
                New-UDTypography -Text 'Saved wizard runs per customer. Choose a customer to see its definitions.' -Variant 'body2' -Sx @{ color = 'text.secondary' }
            }
            New-UDButton -Text '+ New definition' -Variant 'contained' -Disabled:($authorCustomers.Count -eq 0) -OnClick {
                Show-UDModal -Header { New-UDTypography -Text 'New install definition' -Variant 'h6' } -Content {
                    New-UDSelect -Id 'newDefinitionCustomer' -Sx @{ '& .MuiSelect-select' = @{ paddingLeft = '14px'; paddingTop = '10px'; paddingBottom = '10px' } } -Label 'Customer' -Variant 'outlined' -FullWidth -DefaultValue $(if ($authorCustomers.Count -eq 1) { $authorCustomers[0].Id }) -Option {
                        foreach ($customer in $authorCustomers) {
                            New-UDSelectOption -Name $customer.Name -Value $customer.Id
                        }
                    }
                    New-UDTextbox -Id 'newDefinitionName' -Label 'Definition name' -HelperText 'Letters, digits, and hyphens, for example SQL-DEV-01' -FullWidth
                    New-UDTextbox -Id 'newDefinitionOwner' -Label 'Owner (optional)' -HelperText 'Person or team responsible; defaults to you' -FullWidth
                } -Footer {
                    New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                    New-UDButton -Text 'Create and open the wizard' -Variant 'contained' -OnClick {
                        $customerId = (Get-UDElement -Id 'newDefinitionCustomer').value
                        if ([string]::IsNullOrWhiteSpace($customerId)) {
                            Show-UDToast -Message 'Choose a customer.'
                            return
                        }
                        try {
                            $definition = New-SqlWizardAppDefinition -CustomerId $customerId -Name ([string](Get-UDElement -Id 'newDefinitionName').value).Trim() -Owner (Get-UDElement -Id 'newDefinitionOwner').value -Confirm:$false
                            Hide-UDModal
                            Invoke-UDRedirect -Url "/wizard/$($definition.Id)"
                        }
                        catch {
                            Show-UDToast -Message "The definition was not created: $($_.Exception.Message)" -Duration 10000
                        }
                    }
                }
            }
        }

        $customers = @(Get-SqlWizardAppCustomer)
        if ($customers.Count -eq 0) {
            # Windows group SIDs arrive as roles too; only the named PSU roles help the reader.
            $roleList = @($Roles | Where-Object -FilterScript { -not [string]::IsNullOrWhiteSpace($_) -and $_ -notmatch '^S-1-\d+(-\d+)+$' }) -join ', '
            if (-not $roleList) { $roleList = 'none' }
            New-UDAlert -Severity 'info' -Text "You have no customer role yet, so there is nothing to show. Ask an administrator to add you to the Reader or Author group of your customer. Your PSU roles: $roleList."
            return
        }
        $allDefinitions = @(Get-SqlWizardAppDefinition)

        # One card per customer with its definition count; a click opens the customer's definition page.
        New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'grid'; gridTemplateColumns = 'repeat(auto-fill, minmax(260px, 1fr))'; gap = '16px'; marginTop = '16px' } } -Content {
            foreach ($customer in $customers) {
                $cardCustomerId = $customer.Id
                $customerDefinitions = @($allDefinitions | Where-Object -FilterScript { $_.CustomerId -eq $cardCustomerId })
                $statusCounts = @($customerDefinitions | Group-Object -Property Status | Sort-Object -Property Name | ForEach-Object -Process { "$($_.Count) $($_.Name.ToLowerInvariant())" })
                New-UDCard -Id "customerCard-$cardCustomerId" -Style @{ cursor = 'pointer'; height = '100%'; border = '1px solid #e5e7eb' } -OnClick {
                    Invoke-UDRedirect -Url "/definitions/$cardCustomerId"
                } -Content {
                    New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'center' -Children {
                        New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                            New-UDIcon -Icon 'Building' -Style @{ color = '#1f3a5f' }
                            New-UDTypography -Text $customer.Name -Variant 'subtitle1' -Style @{ fontWeight = '600' }
                        }
                        New-UDChip -Label $customer.Permission -Size 'small' -Variant 'outlined'
                    }
                    New-UDTypography -Text ([string]$customerDefinitions.Count) -Variant 'h4' -Style @{ fontWeight = '600'; color = '#1f3a5f'; marginTop = '8px' }
                    New-UDTypography -Text $(if ($customerDefinitions.Count -eq 1) { 'install definition' } else { 'install definitions' }) -Variant 'body2' -Sx @{ color = 'text.secondary' }
                    New-UDTypography -Text $(if ($statusCounts.Count) { $statusCounts -join ', ' } else { 'none yet' }) -Variant 'caption' -Sx @{ color = 'text.secondary' }
                }
            }
        }
    }
    & $requestSummary $false
}
