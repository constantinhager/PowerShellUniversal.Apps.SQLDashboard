function Show-SqlWizardAppCustomerSoftware {
    <#
    .SYNOPSIS
        Draws the software form of one customer, for Customer > Software and Administration > Software.

    .DESCRIPTION
        Draws the values Get-SqlWizardAppCustomerSoftware returns for one
        customer (mockup 9-4, plan P57): the required SSMS version (follow
        the global version or an own one), the SSMS layout share with its
        script, and per community tool the archive the customer's packages
        carry, its own or the MSP's, with Download from GitHub, Upload zip,
        and Use the MSP's. The buttons call the app commands, which check
        again who may change the values; without CanEdit the form is read-only.
        It reads no data itself: the page passes the values and refreshes
        the given elements after a change.

    .PARAMETER Software
        One entry of Get-SqlWizardAppCustomerSoftware, with the GitHub state
        of the archives when the page asked for it.

    .PARAMETER LatestSsms
        The current SSMS version of Microsoft's release channel, from
        Get-SqlWizardAppSsmsVersion -CheckMicrosoft; empty when unknown.

    .PARAMETER RefreshId
        IDs of the dynamic elements to refresh after a change, such as the
        element that draws this form.

    .EXAMPLE
        Show-SqlWizardAppCustomerSoftware -Software $software -RefreshId 'customerSoftwareView'

        Draws the form and refreshes customerSoftwareView after each change.

    .OUTPUTS
        System.Object
    #>
    [CmdletBinding()]
    [OutputType([System.Object])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RefreshId', Justification = 'Read in the click handlers, which PowerShell Universal runs later.')]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Software,

        [Parameter()]
        [string]
        $LatestSsms,

        [Parameter()]
        [string[]]
        $RefreshId = @()
    )

    $customerId = [string]$Software.CustomerId
    $latestSsmsText = [string]$LatestSsms
    $customerName = [string]$Software.CustomerName
    $canEdit = [bool]$Software.CanEdit
    $modeId = "softwareSsmsMode-$customerId"
    $versionId = "softwareSsmsVersion-$customerId"
    $shareId = "softwareShare-$customerId"
    $muted = @{ color = 'text.secondary' }
    # PSU gives a handler only the variables it names itself; a column's OnRender gets none of them.
    $refreshIds = @($RefreshId)
    $refreshList = $refreshIds -join ','
    $initialMode = if ($Software.SsmsSource -eq 'Own') { 'Own' } else { 'Global' }
    # A new key per drawing: a choice that was not saved does not outlive the form.
    $modeKey = "$customerId-$([guid]::NewGuid().ToString('N'))"

    if (-not $canEdit) {
        $owner = if ($Software.ManagedBy -eq 'Customer') { "$customerName manages its software; its Admin role or a PSU Administrator changes it." } else { "The MSP manages the software of $customerName; a PSU Administrator changes it on Administration > Software." }
        New-UDAlert -Severity 'info' -Text "Read-only. $owner"
    }

    New-UDTypography -Text 'SQL Server Management Studio' -Variant 'h6' -Sx @{ mt = 1 }
    New-UDGrid -Container -Spacing 4 -Children {
        New-UDGrid -Item -ExtraSmallSize 12 -MediumSize 7 -Children {
            New-UDTypography -Text 'Required version' -Variant 'subtitle2'
            $globalText = if ($Software.GlobalSsms) { "global $($Software.GlobalSsms)" } else { 'no global version set' }
            New-UDRadioGroup -Id $modeId -Value $initialMode -Disabled:(-not $canEdit) -OnChange {
                if (-not $Session:SqlWizardSsmsMode) {
                    $Session:SqlWizardSsmsMode = @{}
                }
                $Session:SqlWizardSsmsMode[$modeKey] = [string]$EventData
            } -Children {
                New-UDRadio -Label "Follow the MSP $([char]0x2014) $globalText" -Value 'Global'
                New-UDRadio -Label 'Own version' -Value 'Own'
            }
            New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                New-UDTextbox -Id $versionId -Label 'Own version' -Placeholder '22.14.0' -Value $Software.SsmsVersion -Disabled:(-not $canEdit)
                if ($canEdit) {
                    New-UDButton -Text 'Save' -Variant 'outlined' -Size 'small' -ShowLoading -OnClick {
                        try {
                            $mode = if ($Session:SqlWizardSsmsMode -and $Session:SqlWizardSsmsMode[$modeKey]) { $Session:SqlWizardSsmsMode[$modeKey] } else { $initialMode }
                            $saved = if ($mode -eq 'Own') {
                                Set-SqlWizardAppSsmsVersion -CustomerId $customerId -Version ([string](Get-UDElement -Id $versionId).value) -Confirm:$false
                            }
                            else {
                                Set-SqlWizardAppSsmsVersion -CustomerId $customerId -FollowGlobal -Confirm:$false
                            }
                            Show-UDToast -Message "$customerName requires SSMS $(if ($saved.RequiredSsms) { $saved.RequiredSsms } else { '(not set)' }) $(if ($saved.SsmsSource -eq 'Own') { '(own version)' } else { '(global)' }) from now on."
                            foreach ($id in $refreshIds) { Sync-UDElement -Id $id }
                        }
                        catch {
                            Show-UDToast -Message "The required SSMS version of $customerName was not changed: $($_.Exception.Message)" -Duration 12000
                        }
                    }
                }
                if ($latestSsmsText) {
                    $latestVersion = $latestSsmsText
                    $behind = -not $Software.RequiredSsms -or ([version]$Software.RequiredSsms -lt [version]$latestVersion)
                    if ($behind -and $canEdit) {
                        New-UDButton -Text "Require $latestVersion" -Variant 'contained' -Size 'small' -ShowLoading -OnClick {
                            try {
                                $null = Set-SqlWizardAppSsmsVersion -CustomerId $customerId -Version $latestVersion -Confirm:$false
                                Show-UDToast -Message "$customerName requires SSMS $latestVersion from now on; refresh its layout share."
                                foreach ($id in $refreshIds) { Sync-UDElement -Id $id }
                            }
                            catch {
                                Show-UDToast -Message "The required SSMS version of $customerName was not changed: $($_.Exception.Message)" -Duration 12000
                            }
                        }
                    }
                    New-UDChip -Label "Microsoft has $latestVersion" -Size 'small' -Color $(if ($behind) { 'info' } else { 'success' })
                }
            }
            New-UDTypography -Text "Packages generated from now on require this version; the inventory compares $customerName's nodes with it at once." -Variant 'body2' -Sx $muted
        }
        New-UDGrid -Item -ExtraSmallSize 12 -MediumSize 5 -Children {
            New-UDTypography -Text 'Layout share' -Variant 'subtitle2'
            New-UDTextbox -Id $shareId -Value $Software.LayoutPath -Placeholder '\\fileserver\media\SSMS' -FullWidth -Disabled:(-not $canEdit)
            if ($canEdit) {
                $currentShare = [string]$Software.LayoutPath
                New-UDStack -Direction 'row' -Spacing 1 -Children {
                    New-UDButton -Text 'Save' -Variant 'outlined' -Size 'small' -ShowLoading -OnClick {
                        try {
                            $saved = Set-SqlWizardAppSsmsLayout -CustomerId $customerId -Path ([string](Get-UDElement -Id $shareId).value) -Confirm:$false
                            Show-UDToast -Message "$customerName installs SSMS from $(if ($saved.SsmsLayoutPath) { $saved.SsmsLayoutPath } else { 'no share' })."
                            foreach ($id in $refreshIds) { Sync-UDElement -Id $id }
                        }
                        catch {
                            Show-UDToast -Message "The share of $customerName was not changed: $($_.Exception.Message)" -Duration 12000
                        }
                    }
                    New-UDButton -Text 'Download script' -Variant 'outlined' -Size 'small' -Disabled:(-not $currentShare) -OnClick {
                        try {
                            $layoutScript = Get-SqlWizardAppSsmsLayoutScript -CustomerId $customerId
                            Start-UDDownload -StringData $layoutScript.Content -FileName $layoutScript.FileName -ContentType 'text/plain'
                        }
                        catch {
                            Show-UDToast -Message "The script was not created: $($_.Exception.Message)" -Duration 12000
                        }
                    }
                }
            }
            New-UDTypography -Text "The script runs in $customerName's network on a computer with internet access and write access to the share, and refreshes the layout to the required version. The nodes read the share as their computer account." -Variant 'body2' -Sx $muted
        }
    }

    New-UDTypography -Text 'Community tools' -Variant 'h6' -Sx @{ mt = 3 }
    $rows = @(foreach ($archive in @($Software.Archives)) {
            [pscustomobject]@{
                Name      = $archive.Name
                Label     = $archive.Label
                SourceUrl = $archive.SourceUrl
                Source    = $archive.Source
                Present   = [bool]$archive.Present
                Commit    = if ($archive.Commit) { $archive.Commit.Substring(0, 7) } else { '' }
                Stored    = if ($archive.Present -and $archive.Updated) { $archive.Updated.ToString('yyyy-MM-dd') } else { '' }
                GitHub    = [string]$archive.GitHubStatus
                Latest    = if ($archive.LatestDate) { $archive.LatestDate.ToLocalTime().ToString('yyyy-MM-dd') } else { '' }
                Compare   = $archive.CompareUrl
                Problem   = $archive.GitHubError
                # The action column needs a property of its own: PSU keys table columns by property.
                Action    = $archive.Name
                # OnRender sees only the row, so the row carries what the buttons need.
                CustomerId   = $customerId
                CustomerName = $customerName
                CanEdit      = $canEdit
                Refresh      = $refreshList
            }
        })
    New-UDTable -Data $rows -Dense -RemoveCard -Columns @(
        New-UDTableColumn -Property 'Label' -Title 'Tool' -OnRender {
            New-UDLink -Text $EventData.Label -Url $EventData.SourceUrl -OpenInNewWindow
        }
        New-UDTableColumn -Property 'Source' -Title "Archive used by $customerName" -OnRender {
            if (-not $EventData.Present) {
                New-UDChip -Label 'Missing' -Size 'small' -Color 'warning'
            }
            else {
                New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                    New-UDChip -Label $(if ($EventData.Source -eq 'Own') { 'Own' } else { "MSP's" }) -Size 'small' -Color $(if ($EventData.Source -eq 'Own') { 'success' } else { 'default' }) -Variant 'outlined'
                    if ($EventData.Commit) { New-UDTypography -Text $EventData.Commit -Variant 'body2' -Sx @{ fontFamily = 'Consolas, monospace' } }
                }
            }
        }
        New-UDTableColumn -Property 'Stored' -Title 'Stored'
        New-UDTableColumn -Property 'GitHub' -Title 'GitHub' -OnRender {
            switch ($EventData.GitHub) {
                'Current' { New-UDChip -Label 'Current' -Size 'small' -Color 'success' }
                'Newer' {
                    New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                        New-UDChip -Label "Newer from $($EventData.Latest)" -Size 'small' -Color 'info'
                        New-UDLink -Text 'What changed' -Url $EventData.Compare -OpenInNewWindow
                    }
                }
                'Unknown' { New-UDChip -Label 'Unknown' -Size 'small' }
                'Missing' { New-UDTypography -Text "Newest from $($EventData.Latest)" -Variant 'body2' }
                'NotChecked' {
                    New-UDTooltip -Text ([string]$EventData.Problem) -Content {
                        New-UDChip -Label 'Not checked' -Size 'small' -Variant 'outlined'
                    }
                }
                default { }
            }
        }
        New-UDTableColumn -Property 'Action' -Title ' ' -OnRender {
            if ($EventData.CanEdit) {
                $customerId = [string]$EventData.CustomerId
                $customerName = [string]$EventData.CustomerName
                $refreshIds = @(([string]$EventData.Refresh).Split(',', [System.StringSplitOptions]::RemoveEmptyEntries))
                $toolName = $EventData.Name
                $toolLabel = $EventData.Label
                $isOwn = $EventData.Source -eq 'Own' -and $EventData.Present
                New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                    New-UDButton -Text 'Download from GitHub' -Variant 'outlined' -Size 'small' -ShowLoading -OnClick {
                        try {
                            $stored = Save-SqlWizardAppToolArchive -CustomerId $customerId -Name $toolName -FromGitHub -Confirm:$false
                            Show-UDToast -Message "Stored $customerName's own $toolLabel archive ($($stored.SizeKB) KB)."
                            foreach ($id in $refreshIds) { Sync-UDElement -Id $id }
                        }
                        catch {
                            Show-UDToast -Message "The $toolLabel archive was not stored: $($_.Exception.Message)" -Duration 12000
                        }
                    }
                    New-UDUpload -Id "customerToolUpload-$customerId-$toolName" -Text 'Upload zip' -Accept '.zip' -HideUploadedFileName -OnUpload {
                        # PSU saves the upload to a temporary file; the base64 body is the fallback when it does not.
                        $uploadPath = [string]$EventData.FileName
                        $decoded = $null
                        try {
                            if (-not $uploadPath -or -not (Test-Path -LiteralPath $uploadPath -PathType Leaf)) {
                                $decoded = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "SqlWizardUpload-$([guid]::NewGuid().ToString('N')).zip"
                                [System.IO.File]::WriteAllBytes($decoded, [System.Convert]::FromBase64String(($Body | ConvertFrom-Json).data))
                                $uploadPath = $decoded
                            }
                            $stored = Save-SqlWizardAppToolArchive -CustomerId $customerId -Name $toolName -Path $uploadPath -Confirm:$false
                            Show-UDToast -Message "Stored $customerName's own $toolLabel archive ($($stored.SizeKB) KB)."
                            foreach ($id in $refreshIds) { Sync-UDElement -Id $id }
                        }
                        catch {
                            Show-UDToast -Message "The $toolLabel archive was not stored: $($_.Exception.Message)" -Duration 12000
                        }
                        finally {
                            if ($decoded) {
                                Remove-Item -LiteralPath $decoded -Force -ErrorAction SilentlyContinue
                            }
                        }
                    }
                    if ($isOwn) {
                        New-UDButton -Text "Use the MSP's" -Variant 'text' -Size 'small' -Color 'error' -OnClick {
                            try {
                                Remove-SqlWizardAppToolArchive -CustomerId $customerId -Name $toolName -Confirm:$false
                                Show-UDToast -Message "$customerName's packages carry the MSP's $toolLabel archive again."
                                foreach ($id in $refreshIds) { Sync-UDElement -Id $id }
                            }
                            catch {
                                Show-UDToast -Message "The archive was not removed: $($_.Exception.Message)" -Duration 12000
                            }
                        }
                    }
                }
            }
        }
    )
    New-UDTypography -Text "An own archive replaces the MSP's for $customerName's packages only; Use the MSP's removes it. Packages generated earlier keep the archive they carry." -Variant 'body2' -Sx ($muted + @{ mt = 1 })
}
