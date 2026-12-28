# Customer > Inventory (phase 2 plan WP17, P55, P56; mockup 9-2A chosen 2026-12-28).
# One row per node and instance; the SSMS flag compares with the version required today. Click handlers call module commands only.
New-UDPage -Name 'Inventory' -Url '/inventory' -Content {
    $customers = @(Get-SqlWizardAppCustomer)
    if ($customers.Count -eq 0) {
        New-UDAlert -Severity 'info' -Text 'You see the inventory of no customer. A customer role grants it.'
        return
    }
    if (-not $Session:SqlWizardInventoryCustomerId -or $Session:SqlWizardInventoryCustomerId -notin $customers.Id) {
        $Session:SqlWizardInventoryCustomerId = $customers[0].Id
    }
    if (-not $Session:SqlWizardInventoryFilter) {
        $Session:SqlWizardInventoryFilter = 'All'
    }

    New-UDDynamic -Id 'inventoryView' -Content {
        $customer = Get-SqlWizardAppCustomer | Where-Object -Property Id -EQ $Session:SqlWizardInventoryCustomerId | Select-Object -First 1
        if (-not $customer) {
            New-UDAlert -Severity 'error' -Text 'This customer does not exist, is deactivated, or you have no role for it.'
            return
        }
        $allNodes = @(Get-SqlWizardAppNodeInventory -CustomerId $customer.Id)
        $attention = @($allNodes | Where-Object -Property NeedsAttention)
        $nodes = if ($Session:SqlWizardInventoryFilter -eq 'Attention') { $attention } else { $allNodes }
        $software = Get-SqlWizardAppCustomerSoftware -CustomerId $customer.Id -SkipArchives
        $flagStyle = @{
            Current      = @{ backgroundColor = '#ecfdf3'; color = '#166534'; border = '1px solid #9fdcb5' }
            Older        = @{ backgroundColor = '#fff7e6'; color = '#92400e'; border = '1px solid #f5c97a' }
            OutOfSupport = @{ backgroundColor = '#fdecec'; color = '#b91c1c'; border = '1px solid #f3b4b4' }
            NotCollected = @{ backgroundColor = '#fdecec'; color = '#b91c1c'; border = '1px solid #f3b4b4' }
            None         = @{ backgroundColor = '#f3f4f6'; color = '#6b7280'; border = '1px solid #d1d5db' }
            NotSet       = @{ backgroundColor = '#f3f4f6'; color = '#6b7280'; border = '1px solid #d1d5db' }
        }
        $toolLabel = @{ MaintenanceSolution = 'Ola'; WhoIsActive = 'WhoIsActive'; FirstResponderKit = 'FRK' }
        $chip = {
            param ([string]$Text, [hashtable]$Style)
            New-UDElement -Tag 'span' -Attributes @{ style = ($Style + @{ display = 'inline-block'; fontSize = '12px'; borderRadius = '10px'; padding = '1px 9px'; marginLeft = '6px'; whiteSpace = 'nowrap' }) } -Content { $Text }
        }
        $cell = @{ padding = '8px'; borderBottom = '1px solid #e2e8f0'; verticalAlign = 'top'; fontSize = '14px' }
        $muted = @{ color = '#6b7280'; fontSize = '12px' }

        New-UDCard -Content {
            New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'flex-start' -Children {
                New-UDStack -Direction 'column' -Spacing 0 -Children {
                    New-UDTypography -Text 'Inventory' -Variant 'h5'
                    New-UDTypography -Text "$($customer.Name) $([char]0x00B7) required SSMS $(if ($software.RequiredSsms) { "$($software.RequiredSsms) ($(if ($software.SsmsSource -eq 'Own') { 'own version' } else { 'global' }))" } else { 'not set' })" -Variant 'body2' -Sx @{ color = 'text.secondary' }
                }
                New-UDStack -Direction 'row' -Spacing 2 -AlignItems 'center' -Children {
                    if ($customer.Permission -eq 'Author') {
                        Show-SqlWizardAppResultUpload -Text 'Upload inventory' -RefreshId 'inventoryView'
                    }
                    New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; border = '1px solid #cbd5e1'; borderRadius = '6px'; overflow = 'hidden' } } -Content {
                        foreach ($filter in @(@{ Name = 'All'; Label = "All ($($allNodes.Count))" }, @{ Name = 'Attention'; Label = "Needs attention ($($attention.Count))" })) {
                            $filterName = $filter.Name
                            New-UDButton -Text $filter.Label -Size 'small' -Variant $(if ($Session:SqlWizardInventoryFilter -eq $filter.Name) { 'contained' } else { 'text' }) -Style @{ borderRadius = '0'; textTransform = 'none'; padding = '6px 14px' } -OnClick {
                                $Session:SqlWizardInventoryFilter = $filterName
                                Sync-UDElement -Id 'inventoryView'
                            }
                        }
                    }
                }
            }
            if ($customers.Count -gt 1) {
                New-UDElement -Tag 'div' -Attributes @{ style = @{ marginTop = '16px'; maxWidth = '320px' } } -Content {
                    New-UDSelect -Id 'inventoryCustomer' -Sx @{ '& .MuiSelect-select' = @{ paddingLeft = '14px'; paddingTop = '10px'; paddingBottom = '10px' } } -Label 'Customer' -Variant 'outlined' -FullWidth -DefaultValue $customer.Id -Option {
                        foreach ($choice in $customers) {
                            New-UDSelectOption -Name $choice.Name -Value $choice.Id
                        }
                    } -OnChange {
                        $Session:SqlWizardInventoryCustomerId = $EventData
                        Sync-UDElement -Id 'inventoryView'
                    }
                }
            }
            New-UDTypography -Text 'What the last run found on each node: every package run writes a signed inventory next to its logs (results\inventory-<run id>.json); upload it within 24 hours. The SSMS flag compares with the version required today, so raising it marks older nodes at once.' -Variant 'body2' -Sx @{ color = 'text.secondary'; marginTop = '12px'; marginBottom = '8px' }

            if ($nodes.Count -eq 0) {
                New-UDAlert -Severity 'info' -Text $(if ($Session:SqlWizardInventoryFilter -eq 'Attention') { 'No node needs attention.' } else { 'No inventory yet. Run a package of this customer and upload results\inventory-<run id>.json.' })
                return
            }
            New-UDElement -Tag 'table' -Attributes @{ style = @{ width = '100%'; borderCollapse = 'collapse' } } -Content {
                New-UDElement -Tag 'tr' -Content {
                    foreach ($heading in 'Node', 'SSMS', 'Instance', 'SQL Server build', 'Tools', 'Collected') {
                        New-UDElement -Tag 'th' -Attributes @{ style = @{ textAlign = 'left'; padding = '8px'; borderBottom = '1px solid #cbd5e1'; fontSize = '14px' } } -Content { $heading }
                    }
                }
                foreach ($node in $nodes) {
                    $nodeName = $node.ComputerName
                    $nodeCustomerId = $node.CustomerId
                    $instances = @($node.Instances)
                    $rowCount = [Math]::Max(1, $instances.Count)
                    for ($index = 0; $index -lt $rowCount; $index++) {
                        $instance = if ($instances.Count -gt 0) { $instances[$index] } else { $null }
                        New-UDElement -Tag 'tr' -Content {
                            if ($index -eq 0) {
                                New-UDElement -Tag 'td' -Attributes @{ rowSpan = $rowCount; style = $cell } -Content {
                                    New-UDLink -Text $nodeName -OnClick {
                                        $history = @(Get-SqlWizardAppNodeInventory -CustomerId $nodeCustomerId -ComputerName $nodeName -History)
                                        Show-UDModal -Header { New-UDTypography -Text "History of $nodeName" -Variant 'h6' } -Content {
                                            New-UDElement -Tag 'table' -Attributes @{ style = @{ width = '100%'; borderCollapse = 'collapse'; fontSize = '14px' } } -Content {
                                                New-UDElement -Tag 'tr' -Content {
                                                    foreach ($heading in 'Collected', 'From', 'SSMS', 'Instances', 'Uploaded by') {
                                                        New-UDElement -Tag 'th' -Attributes @{ style = @{ textAlign = 'left'; padding = '6px 8px'; borderBottom = '1px solid #cbd5e1' } } -Content { $heading }
                                                    }
                                                }
                                                foreach ($entry in $history) {
                                                    New-UDElement -Tag 'tr' -Content {
                                                        foreach ($value in @(
                                                                $entry.CollectedAt.ToLocalTime().ToString('yyyy-MM-dd HH:mm')
                                                                "$($entry.DefinitionName) v$($entry.Version)"
                                                                $(if ($entry.Error) { 'not collected' } elseif ($entry.Ssms.Count -gt 0) { $entry.Ssms -join ', ' } else { 'none' })
                                                                (@($entry.Instances | ForEach-Object -Process { "$($_.Name) $($_.Build)" }) -join ', ')
                                                                $entry.UploadedBy
                                                            )) {
                                                            New-UDElement -Tag 'td' -Attributes @{ style = @{ padding = '6px 8px'; borderBottom = '1px solid #e2e8f0' } } -Content { [string]$value }
                                                        }
                                                    }
                                                }
                                            }
                                        } -Footer {
                                            New-UDButton -Text 'Close' -OnClick { Hide-UDModal }
                                        } -FullWidth -MaxWidth 'md'
                                    }
                                    if ($node.Os) {
                                        New-UDElement -Tag 'div' -Attributes @{ style = $muted } -Content { $node.Os }
                                    }
                                }
                                New-UDElement -Tag 'td' -Attributes @{ rowSpan = $rowCount; style = $cell } -Content {
                                    if ($node.Ssms.Count -gt 0) { $node.Ssms -join ', ' } elseif (-not $node.Error) { [char]0x2013 }
                                    & $chip $node.SsmsFlagText $flagStyle[$node.SsmsFlag]
                                }
                            }
                            if ($node.Error -and $index -eq 0) {
                                New-UDElement -Tag 'td' -Attributes @{ colSpan = 3; style = $cell } -Content {
                                    New-UDElement -Tag 'span' -Attributes @{ style = @{ color = '#b91c1c' } } -Content { $node.Error }
                                }
                            }
                            elseif (-not $instance) {
                                New-UDElement -Tag 'td' -Attributes @{ colSpan = 3; style = $cell } -Content {
                                    New-UDElement -Tag 'span' -Attributes @{ style = $muted } -Content { 'No SQL Server instance' }
                                }
                            }
                            else {
                                New-UDElement -Tag 'td' -Attributes @{ style = $cell } -Content { $instance.Name }
                                New-UDElement -Tag 'td' -Attributes @{ style = $cell } -Content {
                                    $instance.Build
                                    $detail = @($instance.Level, $instance.Edition | Where-Object -FilterScript { $_ }) -join " $([char]0x00B7) "
                                    if ($detail) {
                                        New-UDElement -Tag 'div' -Attributes @{ style = $muted } -Content { $detail }
                                    }
                                    if ($instance.Error) {
                                        New-UDElement -Tag 'div' -Attributes @{ style = @{ color = '#b91c1c'; fontSize = '12px' } } -Content { $instance.Error }
                                    }
                                }
                                New-UDElement -Tag 'td' -Attributes @{ style = $cell } -Content {
                                    if (@($instance.Tools).Count -eq 0) {
                                        New-UDElement -Tag 'span' -Attributes @{ style = $muted } -Content { 'none' }
                                    }
                                    foreach ($tool in @($instance.Tools)) {
                                        & $chip "$($toolLabel[$tool.Name]) $($tool.Version)".Trim() @{ backgroundColor = '#f8fafc'; color = '#334155'; border = '1px solid #cbd5e1' }
                                    }
                                }
                            }
                            if ($index -eq 0) {
                                New-UDElement -Tag 'td' -Attributes @{ rowSpan = $rowCount; style = $cell } -Content {
                                    $node.CollectedAt.ToLocalTime().ToString('yyyy-MM-dd HH:mm')
                                    New-UDElement -Tag 'div' -Attributes @{ style = $muted } -Content { "$($node.DefinitionName) v$($node.Version) $([char]0x00B7) $($node.UploadedBy)" }
                                    # Plan P58: an inventory nobody refreshed needs attention, whatever its SSMS flag.
                                    if ($node.Stale) {
                                        New-UDElement -Tag 'div' -Attributes @{ style = @{ marginTop = '4px' } } -Content { & $chip $node.StaleText $flagStyle['Older'] }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            New-UDTypography -Text "SSMS flags: Current at or above the required version; Older than $(if ($software.RequiredSsms) { $software.RequiredSsms } else { 'the required version' }) for SSMS 22 below it; Out of support for an earlier major version; Not collected when the run could not reach the node. Not refreshed when the newest inventory is older than 30 days. Click a node for its earlier inventories." -Variant 'caption' -Sx @{ display = 'block'; marginTop = '8px'; color = 'text.secondary' }
        }
    }
}
