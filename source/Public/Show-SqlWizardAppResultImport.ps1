function Show-SqlWizardAppResultImport {
    <#
    .SYNOPSIS
        Draws the outcome of one uploaded file in the upload dialog.

    .DESCRIPTION
        Phase 2 WP16 and WP17 (spec V3, plan P53 to P56). For an accepted
        check result: the package, key, and collector, and per request the
        check and the status change. For an accepted inventory: the same
        header, and per node its SSMS versions, instances, and what changed,
        or that PSU keeps a newer inventory of it. For a refused file: every
        check with its mark, and the reason of each failed one. The function
        exists so that the upload handler, which PowerShell Universal runs in
        another runspace, can reach it as a module command.

    .PARAMETER Import
        The result of Import-SqlWizardAppResultFile.

    .EXAMPLE
        Show-SqlWizardAppResultImport -Import (Import-SqlWizardAppResultFile -Content $text -FileName $name)

        Draws the outcome of the file.

    .OUTPUTS
        System.Object
    #>
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Import
    )

    $cellStyle = @{ padding = '6px 8px'; borderBottom = '1px solid #e2e8f0'; verticalAlign = 'top' }
    $table = {
        param ([string[]]$Heading, [object[]]$Rows)
        # Taken into locals here: the analyzer does not count a use inside the nested Content blocks.
        $headingTexts = $Heading
        $rowItems = $Rows
        New-UDElement -Tag 'table' -Attributes @{ style = @{ width = '100%'; borderCollapse = 'collapse'; marginTop = '8px'; fontSize = '14px' } } -Content {
            New-UDElement -Tag 'tr' -Content {
                foreach ($text in $headingTexts) {
                    New-UDElement -Tag 'th' -Attributes @{ style = @{ textAlign = 'left'; padding = '6px 8px'; borderBottom = '1px solid #cbd5e1' } } -Content { $text }
                }
            }
            foreach ($row in $rowItems) {
                New-UDElement -Tag 'tr' -Content {
                    foreach ($cell in $row) {
                        New-UDElement -Tag 'td' -Attributes @{ style = $cellStyle } -Content { [string]$cell }
                    }
                }
            }
        }
    }

    $kindText = if ($Import.Kind -eq 'Inventory') { 'inventory' } else { 'check result' }
    New-UDTypography -Text $Import.FileName -Variant 'caption' -Sx @{ display = 'block'; marginTop = '12px'; fontFamily = 'Consolas, monospace' }
    if (-not $Import.Accepted) {
        New-UDAlert -Severity 'error' -Text "Refused, nothing changed. PSU accepts an $kindText only when all of these hold:"
        foreach ($check in $Import.Checks) {
            $mark = if ($check.Passed -eq $true) { [char]0x2714 } elseif ($check.Passed -eq $false) { [char]0x2718 } else { [char]0x2013 }
            $color = if ($check.Passed -eq $true) { '#166534' } elseif ($check.Passed -eq $false) { '#b91c1c' } else { '#6b7280' }
            New-UDElement -Tag 'div' -Attributes @{ style = @{ marginTop = '6px'; color = $color } } -Content {
                "$mark $($check.Label)"
                if ($check.Passed -eq $false -and $check.Detail) {
                    New-UDElement -Tag 'div' -Attributes @{ style = @{ marginLeft = '20px'; fontSize = '13px' } } -Content { $check.Detail }
                }
            }
        }
        return
    }

    $hashText = if ($Import.ContentHash.Length -ge 12) { $Import.ContentHash.Substring(0, 12) } else { $Import.ContentHash }
    $collected = if ($Import.CollectedAt) { $Import.CollectedAt.ToLocalTime().ToString('yyyy-MM-dd HH:mm') } else { '' }
    $header = "$($Import.DefinitionName) v$($Import.Version) $([char]0x00B7) content hash $hashText $([char]0x00B7) key $($Import.KeyId) $([char]0x00B7) collected $collected by $($Import.Collector)"
    if ($Import.Kind -eq 'Inventory') {
        $kept = @($Import.Nodes | Where-Object -FilterScript { -not $_.Stored })
        if ($kept.Count -gt 0 -and $kept.Count -eq @($Import.Nodes).Count) {
            New-UDAlert -Severity 'warning' -Text 'Accepted, nothing changed: PSU already holds a newer inventory of every node in the file.'
        }
        else {
            New-UDAlert -Severity 'success' -Text 'Inventory accepted.'
        }
        New-UDTypography -Text $header -Variant 'body2' -Sx @{ marginTop = '8px'; color = 'text.secondary' }
        $rows = [System.Collections.Generic.List[object]]::new()
        foreach ($node in $Import.Nodes) {
            $ssmsText = if ($node.Error) { 'not collected' } elseif (@($node.Ssms).Count -gt 0) { @($node.Ssms) -join ', ' } else { 'none' }
            $instanceText = if ($node.Error) { $node.Error } else { @($node.Instances) -join ', ' }
            $rows.Add(@($node.ComputerName, $ssmsText, $instanceText, $node.Change))
        }
        & $table @('Node', 'SSMS', 'Instances', 'Change') $rows.ToArray()
        New-UDTypography -Text 'Customer > Inventory compares each SSMS with the version the customer requires today.' -Variant 'caption' -Sx @{ display = 'block'; marginTop = '8px'; color = 'text.secondary' }
        return
    }

    New-UDAlert -Severity 'success' -Text 'Check result accepted.'
    New-UDTypography -Text $header -Variant 'body2' -Sx @{ marginTop = '8px'; color = 'text.secondary' }
    $rows = [System.Collections.Generic.List[object]]::new()
    foreach ($change in $Import.Changes) {
        $statusText = if ($change.Changed) { "$($change.From) $([char]0x2192) $($change.To)" } elseif ($change.Note) { "$($change.To) ($($change.Note))" } else { $change.To }
        $rows.Add(@($change.Title, $change.Team, $change.Outcome, $statusText))
    }
    & $table @('Request', 'Team', 'Check', 'Status') $rows.ToArray()
    New-UDTypography -Text 'Rows of every team the file covers: the signature, not the uploader, is the proof. Your name is in each timeline.' -Variant 'caption' -Sx @{ display = 'block'; marginTop = '8px'; color = 'text.secondary' }
}
