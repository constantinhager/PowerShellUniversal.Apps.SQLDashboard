# Customer > Requests (phase 2 plan WP15, P22, P47 to P50; mockup 7-2 chosen 2026-12-25).
# A customer role sees every team's requests of the customer, an owner team role only its team's.
# Click handlers call module commands only.
New-UDPage -Name 'Requests' -Url '/requests' -Content {
    $customers = @(Get-SqlWizardAppRequestCustomer)
    if ($customers.Count -eq 0) {
        New-UDAlert -Severity 'info' -Text 'You see the requests of no customer. A customer role or the role <Customer>-OwnerTeam-<Team> grants it.'
        return
    }
    if (-not $Session:SqlWizardRequestCustomerId -or $Session:SqlWizardRequestCustomerId -notin $customers.Id) {
        $Session:SqlWizardRequestCustomerId = $customers[0].Id
    }
    if (-not $Session:SqlWizardRequestFilter) {
        $Session:SqlWizardRequestFilter = 'Open'
    }
    if ($null -eq $Session:SqlWizardRequestExpanded) {
        $Session:SqlWizardRequestExpanded = [System.Collections.Generic.HashSet[string]]::new()
    }

    New-UDDynamic -Id 'requestsView' -Content {
        $customer = Get-SqlWizardAppRequestCustomer | Where-Object -Property Id -EQ $Session:SqlWizardRequestCustomerId | Select-Object -First 1
        if (-not $customer) {
            New-UDAlert -Severity 'error' -Text 'This customer does not exist, is deactivated, or you see none of its requests.'
            return
        }
        $allRequests = @(Get-SqlWizardAppPrerequisiteRequest -CustomerId $customer.Id -Status All)
        $counts = @{
            Open      = @($allRequests | Where-Object -Property Open).Count
            Done      = @($allRequests | Where-Object -FilterScript { $_.Status -cin 'Verified', 'Attested' }).Count
            Cancelled = @($allRequests | Where-Object -Property Status -CEQ 'Cancelled').Count
        }
        $requests = @(switch ($Session:SqlWizardRequestFilter) {
                'Open' { $allRequests | Where-Object -Property Open }
                'Done' { $allRequests | Where-Object -FilterScript { $_.Status -cin 'Verified', 'Attested' } }
                'Cancelled' { $allRequests | Where-Object -Property Status -CEQ 'Cancelled' }
                default { $allRequests }
            })
        $heading = if (-not $customer.AllTeams -and $customer.TeamNames.Count -eq 1) { "Requests for the $($customer.TeamNames[0]) team" } else { 'Requests' }
        $statusStyle = @{
            Created     = @{ backgroundColor = '#eef6ff'; color = '#1d4ed8'; border = '1px solid #a9c5f5' }
            Sent        = @{ backgroundColor = '#eef6ff'; color = '#1d4ed8'; border = '1px solid #a9c5f5' }
            Checking    = @{ backgroundColor = '#eef6ff'; color = '#1d4ed8'; border = '1px solid #a9c5f5' }
            CheckFailed = @{ backgroundColor = '#fdecec'; color = '#b91c1c'; border = '1px solid #f3b4b4' }
            Attested    = @{ backgroundColor = '#fff7e6'; color = '#92400e'; border = '1px solid #f5c97a' }
            Verified    = @{ backgroundColor = '#ecfdf3'; color = '#166534'; border = '1px solid #9fdcb5' }
            Cancelled   = @{ backgroundColor = '#f3f4f6'; color = '#6b7280'; border = '1px solid #d1d5db' }
        }

        New-UDCard -Content {
            New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'flex-start' -Children {
                New-UDStack -Direction 'column' -Spacing 0 -Children {
                    New-UDTypography -Text $heading -Variant 'h5'
                    New-UDTypography -Text $customer.Name -Variant 'body2' -Sx @{ color = 'text.secondary' }
                }
                New-UDStack -Direction 'row' -Spacing 2 -AlignItems 'center' -Children {
                    # WP16 slice 2 (P52 to P54, mockup 8-3): the signed result of -CheckOnly; PSU checks it before anything changes.
                    New-UDButton -Text 'Upload result' -Icon (New-UDIcon -Icon 'Upload') -Variant 'outlined' -Size 'small' -Style @{ textTransform = 'none' } -OnClick {
                        $Session:SqlWizardCheckImport = $null
                        Show-UDModal -Header { New-UDTypography -Text 'Upload a check result' -Variant 'h6' } -Content {
                            New-UDTypography -Text 'The file results\prerequisites-<run id>.json that Install-SqlServer.ps1 -CheckOnly wrote on the run host, within 24 hours.' -Variant 'body2' -Sx @{ color = 'text.secondary'; marginBottom = '12px' }
                            New-UDUpload -Id 'checkResultUpload' -Text 'Choose a file' -Accept '.json' -OnUpload {
                                # PSU saves the upload to a temporary file; the base64 body is the fallback when it does not.
                                $uploadName = if ($EventData.Name) { [string]$EventData.Name } else { 'result.json' }
                                try {
                                    $uploadPath = [string]$EventData.FileName
                                    $bytes = if ($uploadPath -and (Test-Path -LiteralPath $uploadPath -PathType Leaf)) { [System.IO.File]::ReadAllBytes($uploadPath) } else { [System.Convert]::FromBase64String(($Body | ConvertFrom-Json).data) }
                                    $text = [System.Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF)
                                    $Session:SqlWizardCheckImport = Import-SqlWizardAppPrerequisiteResult -Content $text -FileName ([System.IO.Path]::GetFileName($uploadName))
                                }
                                catch {
                                    Show-UDToast -Message "The result was not read: $($_.Exception.Message)" -Duration 12000
                                }
                                Sync-UDElement -Id 'checkResultView'
                                Sync-UDElement -Id 'requestsView'
                            }
                            New-UDDynamic -Id 'checkResultView' -Content {
                                $import = $Session:SqlWizardCheckImport
                                if (-not $import) {
                                    return
                                }
                                New-UDTypography -Text $import.FileName -Variant 'caption' -Sx @{ display = 'block'; marginTop = '12px'; fontFamily = 'Consolas, monospace' }
                                if ($import.Accepted) {
                                    New-UDAlert -Severity 'success' -Text 'Accepted.'
                                    $hashText = if ($import.ContentHash.Length -ge 12) { $import.ContentHash.Substring(0, 12) } else { $import.ContentHash }
                                    New-UDTypography -Text "$($import.DefinitionName) v$($import.Version) $([char]0x00B7) content hash $hashText $([char]0x00B7) key $($import.KeyId) $([char]0x00B7) collected $($import.CollectedAt.ToLocalTime().ToString('yyyy-MM-dd HH:mm')) by $($import.Collector)" -Variant 'body2' -Sx @{ marginTop = '8px'; color = 'text.secondary' }
                                    New-UDElement -Tag 'table' -Attributes @{ style = @{ width = '100%'; borderCollapse = 'collapse'; marginTop = '8px'; fontSize = '14px' } } -Content {
                                        New-UDElement -Tag 'tr' -Content {
                                            foreach ($heading in 'Request', 'Team', 'Check', 'Status') {
                                                New-UDElement -Tag 'th' -Attributes @{ style = @{ textAlign = 'left'; padding = '6px 8px'; borderBottom = '1px solid #cbd5e1' } } -Content { $heading }
                                            }
                                        }
                                        foreach ($change in $import.Changes) {
                                            $statusText = if ($change.Changed) { "$($change.From) $([char]0x2192) $($change.To)" } elseif ($change.Note) { "$($change.To) ($($change.Note))" } else { $change.To }
                                            New-UDElement -Tag 'tr' -Content {
                                                foreach ($cell in $change.Title, $change.Team, $change.Outcome, $statusText) {
                                                    New-UDElement -Tag 'td' -Attributes @{ style = @{ padding = '6px 8px'; borderBottom = '1px solid #e2e8f0' } } -Content { [string]$cell }
                                                }
                                            }
                                        }
                                    }
                                    New-UDTypography -Text 'Rows of every team the file covers: the signature, not the uploader, is the proof. Your name is in each timeline.' -Variant 'caption' -Sx @{ display = 'block'; marginTop = '8px'; color = 'text.secondary' }
                                }
                                else {
                                    New-UDAlert -Severity 'error' -Text 'Refused, nothing changed. PSU accepts a result only when all of these hold:'
                                    foreach ($check in $import.Checks) {
                                        $mark = if ($check.Passed -eq $true) { [char]0x2714 } elseif ($check.Passed -eq $false) { [char]0x2718 } else { [char]0x2013 }
                                        $color = if ($check.Passed -eq $true) { '#166534' } elseif ($check.Passed -eq $false) { '#b91c1c' } else { '#6b7280' }
                                        New-UDElement -Tag 'div' -Attributes @{ style = @{ marginTop = '6px'; color = $color } } -Content {
                                            "$mark $($check.Label)"
                                            if ($check.Passed -eq $false -and $check.Detail) {
                                                New-UDElement -Tag 'div' -Attributes @{ style = @{ marginLeft = '20px'; fontSize = '13px' } } -Content { $check.Detail }
                                            }
                                        }
                                    }
                                }
                            }
                        } -Footer {
                            New-UDButton -Text 'Close' -OnClick { Hide-UDModal }
                        } -FullWidth -MaxWidth 'md'
                    }
                    New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; border = '1px solid #cbd5e1'; borderRadius = '6px'; overflow = 'hidden' } } -Content {
                        foreach ($filter in 'Open', 'Done', 'Cancelled', 'All') {
                            $filterName = $filter
                            $label = if ($filter -eq 'All') { 'All' } else { "$filter ($($counts[$filter]))" }
                            $active = $Session:SqlWizardRequestFilter -eq $filter
                            New-UDButton -Text $label -Size 'small' -Variant $(if ($active) { 'contained' } else { 'text' }) -Style @{ borderRadius = '0'; textTransform = 'none'; padding = '6px 14px' } -OnClick {
                                $Session:SqlWizardRequestFilter = $filterName
                                Sync-UDElement -Id 'requestsView'
                            }
                        }
                    }
                }
            }
            if ($customers.Count -gt 1) {
                New-UDElement -Tag 'div' -Attributes @{ style = @{ marginTop = '16px'; maxWidth = '320px' } } -Content {
                    New-UDSelect -Id 'requestCustomer' -Sx @{ '& .MuiSelect-select' = @{ paddingLeft = '14px'; paddingTop = '10px'; paddingBottom = '10px' } } -Label 'Customer' -Variant 'outlined' -FullWidth -DefaultValue $customer.Id -Option {
                        foreach ($choice in $customers) {
                            New-UDSelectOption -Name $(if ($choice.OpenRequests -gt 0) { "$($choice.Name) ($($choice.OpenRequests) open)" } else { $choice.Name }) -Value $choice.Id
                        }
                    } -OnChange {
                        $Session:SqlWizardRequestCustomerId = $EventData
                        Sync-UDElement -Id 'requestsView'
                    }
                }
            }
            New-UDTypography -Text $(if ($customer.AllTeams) { 'What the owner teams must do before the packages of this customer install. A request is created when a package is generated and moves to newer versions while they still need it.' } else { "What the $($customer.TeamNames -join ' and ') team must do before the packages of $($customer.Name) install. Download the script, review it, and run it with your own rights; then mark the request done." }) -Variant 'body2' -Sx @{ color = 'text.secondary'; marginTop = '12px'; marginBottom = '8px' }

            if ($requests.Count -eq 0) {
                New-UDAlert -Severity 'info' -Text $(switch ($Session:SqlWizardRequestFilter) { 'Open' { 'No open requests.' } 'Done' { 'No request is done yet.' } 'Cancelled' { 'No request was cancelled.' } default { 'No requests yet. They are created when a package with a Handoff step is generated.' } })
                return
            }

            $cellStyle = @{ padding = '8px'; borderBottom = '1px solid #eceef1'; textAlign = 'left'; verticalAlign = 'top' }
            $headStyle = @{ padding = '8px'; borderBottom = '1px solid #eceef1'; textAlign = 'left'; color = '#1f3a5f'; fontWeight = 600; background = '#fafbfc' }
            $headings = @('', 'Request') + $(if ($customer.AllTeams) { @('Team') } else { @() }) + @('Definition', 'Status', 'Since', 'Last change')
            New-UDElement -Tag 'table' -Attributes @{ style = @{ borderCollapse = 'collapse'; width = '100%'; fontSize = '14px' } } -Content {
                New-UDElement -Tag 'tr' -Content {
                    foreach ($headingText in $headings) {
                        New-UDElement -Tag 'th' -Attributes @{ style = $headStyle } -Content { $headingText }
                    }
                }
                $number = 0
                foreach ($request in $requests) {
                    $number++
                    $requestId = $request.Id
                    $expanded = $Session:SqlWizardRequestExpanded.Contains($requestId)
                    $summary = (@($request.Details | Select-Object -First 2) -join '; ')
                    New-UDElement -Tag 'tr' -Attributes @{
                        style   = @{ cursor = 'pointer'; background = $(if ($expanded) { '#f8fafc' } else { 'transparent' }) }
                        onClick = {
                            if (-not $Session:SqlWizardRequestExpanded.Remove($requestId)) {
                                $null = $Session:SqlWizardRequestExpanded.Add($requestId)
                            }
                            Sync-UDElement -Id 'requestsView'
                        }
                    } -Content {
                        New-UDElement -Tag 'td' -Attributes @{ style = $cellStyle + @{ width = '20px'; color = '#6b7280' } } -Content { $(if ($expanded) { '▾' } else { '▸' }) }
                        New-UDElement -Tag 'td' -Attributes @{ style = $cellStyle } -Content {
                            New-UDElement -Tag 'div' -Attributes @{ style = @{ fontWeight = 600 } } -Content { "$number. $($request.Title)" }
                            if ($summary) {
                                New-UDElement -Tag 'div' -Attributes @{ style = @{ fontSize = '12px'; color = '#6b7280' } } -Content { $summary }
                            }
                        }
                        if ($customer.AllTeams) {
                            New-UDElement -Tag 'td' -Attributes @{ style = $cellStyle } -Content { $request.TeamName }
                        }
                        New-UDElement -Tag 'td' -Attributes @{ style = $cellStyle } -Content { "$($request.DefinitionName) v$($request.Version)" }
                        New-UDElement -Tag 'td' -Attributes @{ style = $cellStyle } -Content {
                            New-UDChip -Label $request.Status -Size 'small' -Style $statusStyle[$request.Status]
                        }
                        New-UDElement -Tag 'td' -Attributes @{ style = $cellStyle + @{ whiteSpace = 'nowrap' } } -Content { $request.CreatedAt.ToLocalTime().ToString('yyyy-MM-dd') }
                        New-UDElement -Tag 'td' -Attributes @{ style = $cellStyle } -Content { $(if ($request.LastChange) { $request.LastChange.Message } else { '–' }) }
                    }
                    if (-not $expanded) {
                        continue
                    }
                    $requestTitle = $request.Title
                    $teamName = $request.TeamName
                    New-UDElement -Tag 'tr' -Content {
                        New-UDElement -Tag 'td' -Attributes @{ colSpan = $headings.Count; style = @{ padding = '4px 8px 16px 28px'; borderBottom = '1px solid #eceef1' } } -Content {
                            New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; gap = '24px'; border = '1px solid #e5e7eb'; borderRadius = '6px'; padding = '14px'; flexWrap = 'wrap' } } -Content {
                                New-UDElement -Tag 'div' -Attributes @{ style = @{ flex = '3 1 420px'; minWidth = '0' } } -Content {
                                    New-UDElement -Tag 'div' -Attributes @{ style = @{ fontWeight = 600; marginBottom = '6px' } } -Content { "What the $teamName team does" }
                                    New-UDElement -Tag 'table' -Attributes @{ style = @{ borderCollapse = 'collapse'; width = '100%'; fontSize = '13px' } } -Content {
                                        $rows = @($request.Details | ForEach-Object -Process {
                                                $parts = $_ -split ': ', 2
                                                if ($parts.Count -eq 2) { , @($parts[0], $parts[1], $true) } else { , @('', $_, $false) }
                                            }) + , @('Step', $request.StepName, $false)
                                        foreach ($row in $rows) {
                                            New-UDElement -Tag 'tr' -Content {
                                                New-UDElement -Tag 'td' -Attributes @{ style = @{ padding = '6px 8px'; borderBottom = '1px solid #f1f3f5'; color = '#4b5563'; width = '35%'; verticalAlign = 'top' } } -Content { $row[0] }
                                                New-UDElement -Tag 'td' -Attributes @{ style = @{ padding = '6px 8px'; borderBottom = '1px solid #f1f3f5'; fontFamily = $(if ($row[2]) { 'Consolas, monospace' } else { 'inherit' }); fontSize = $(if ($row[2]) { '12px' } else { '13px' }); wordBreak = 'break-word' } } -Content { $row[1] }
                                            }
                                        }
                                    }
                                    New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; gap = '8px'; marginTop = '12px' } } -Content {
                                        if ($request.Script) {
                                            New-UDButton -Text "Download Request-$($teamName -replace '[^A-Za-z0-9]', '').ps1" -Variant 'contained' -Size 'small' -Style @{ textTransform = 'none' } -OnClick {
                                                try {
                                                    $download = Get-SqlWizardAppRequestScript -Id $requestId
                                                    Start-UDDownload -StringData $download.Content -FileName $download.FileName -ContentType 'text/plain'
                                                    Sync-UDElement -Id 'requestsView'
                                                }
                                                catch {
                                                    Show-UDToast -Message "The script was not downloaded: $($_.Exception.Message)" -Duration 10000
                                                }
                                            }
                                        }
                                        if ($request.CanMarkDone) {
                                            New-UDButton -Text 'Mark done' -Variant 'outlined' -Size 'small' -Style @{ textTransform = 'none' } -OnClick {
                                                Show-UDModal -Header { New-UDTypography -Text "Mark done: $requestTitle" -Variant 'h6' } -Content {
                                                    New-UDStack -Direction 'column' -Spacing 2 -FullWidth -Children {
                                                        New-UDTypography -Text "There is no verification channel yet, so the request becomes Attested: the $teamName team says it is done. The package's prerequisites stage still checks it before any change." -Variant 'body2' -Sx @{ color = 'text.secondary' }
                                                        New-UDTextbox -Id 'requestDoneNote' -Label 'Note (optional)' -Variant 'outlined' -Multiline -Rows 3 -HelperText 'Shows in the timeline, for example the change number. At most 500 characters.' -FullWidth
                                                    }
                                                } -Footer {
                                                    New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                                                    New-UDButton -Text 'Mark done' -Variant 'contained' -OnClick {
                                                        try {
                                                            $null = Complete-SqlWizardAppPrerequisiteRequest -Id $requestId -Note ([string](Get-UDElement -Id 'requestDoneNote').value) -Confirm:$false
                                                            Show-UDToast -Message "Marked done: $requestTitle."
                                                            Hide-UDModal
                                                            Sync-UDElement -Id 'requestsView'
                                                        }
                                                        catch {
                                                            Show-UDToast -Message "The request was not marked done: $($_.Exception.Message)" -Duration 10000
                                                        }
                                                    }
                                                } -MaxWidth 'sm' -FullWidth
                                            }
                                        }
                                    }
                                    if ($request.Script -and $request.Open) {
                                        New-UDTypography -Text "The script holds every open $teamName request of this definition version; review it and run it with your own rights (-WhatIf lists the changes)." -Variant 'caption' -Sx @{ color = 'text.secondary'; display = 'block'; marginTop = '6px' }
                                    }
                                }
                                New-UDElement -Tag 'div' -Attributes @{ style = @{ flex = '2 1 300px'; minWidth = '0' } } -Content {
                                    New-UDElement -Tag 'div' -Attributes @{ style = @{ fontWeight = 600; marginBottom = '6px' } } -Content { 'Timeline' }
                                    foreach ($requestEvent in $request.Events) {
                                        New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; gap = '8px'; alignItems = 'baseline'; padding = '4px 0 4px 12px'; borderLeft = '2px solid #cbd5e1'; fontSize = '13px' } } -Content {
                                            New-UDElement -Tag 'span' -Attributes @{ style = @{ color = '#6b7280'; whiteSpace = 'nowrap' } } -Content { $requestEvent.At.ToLocalTime().ToString('yyyy-MM-dd HH:mm') }
                                            New-UDElement -Tag 'span' -Content {
                                                if ($requestEvent.Status) {
                                                    New-UDChip -Label $requestEvent.Status -Size 'small' -Style ($statusStyle[$requestEvent.Status] + @{ marginRight = '6px'; height = '20px' })
                                                }
                                                $requestEvent.Message
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
