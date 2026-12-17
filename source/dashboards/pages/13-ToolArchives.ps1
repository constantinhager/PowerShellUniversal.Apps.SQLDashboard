New-UDPage -Name 'Tool archives' -Url '/tool-archives' -Role 'Administrator' -Content {
    New-UDCard -Content {
        New-UDTypography -Text 'Tool archives' -Variant 'h5'
        New-UDTypography -Text 'Step 8 of the wizard offers three community tools. Every package carries the archive of each tool its definition chooses, so the run host installs them without internet; a chosen tool without an archive stops Generate. Download an archive from GitHub on the PSU host, or upload the GitHub download (Code > Download ZIP, or a release zip) when the PSU host has no internet. Packages generated earlier keep the archive they carry.' -Variant 'body2' -GutterBottom -Sx @{ color = 'text.secondary' }

        New-UDDynamic -Id 'toolArchiveTable' -Content {
            $archives = @(Get-SqlWizardAppToolArchive | ForEach-Object -Process {
                    [pscustomobject]@{
                        Name      = $_.Name
                        Label     = $_.Label
                        State     = if ($_.Present) { 'Present' } else { 'Missing' }
                        Updated   = if ($_.Present) { $_.Updated.ToString('yyyy-MM-dd HH:mm') } else { '' }
                        Size      = if ($_.Present) { "$($_.SizeKB) KB" } else { '' }
                        Sha256    = if ($_.Present) { $_.Sha256.Substring(0, 12) } else { '' }
                        SourceUrl = $_.SourceUrl
                        # The action column needs a property of its own: PSU keys table columns by property.
                        Action    = $_.Name
                    }
                })

            New-UDTable -Data $archives -Dense -RemoveCard -Columns @(
                New-UDTableColumn -Property 'Label' -Title 'Tool' -OnRender {
                    New-UDLink -Text $EventData.Label -Url $EventData.SourceUrl -OpenInNewWindow
                }
                New-UDTableColumn -Property 'State' -Title 'Archive' -OnRender {
                    New-UDChip -Label $EventData.State -Size 'small' -Color $(if ($EventData.State -eq 'Present') { 'success' } else { 'warning' })
                }
                New-UDTableColumn -Property 'Updated' -Title 'Stored'
                New-UDTableColumn -Property 'Size' -Title 'Size'
                New-UDTableColumn -Property 'Sha256' -Title 'SHA-256'
                New-UDTableColumn -Property 'Action' -Title ' ' -OnRender {
                    $toolName = $EventData.Name
                    $toolLabel = $EventData.Label
                    New-UDStack -Direction 'row' -Spacing 1 -Content {
                        New-UDButton -Text 'Download from GitHub' -Variant 'outlined' -Size 'small' -ShowLoading -OnClick {
                            try {
                                $stored = Save-SqlWizardAppToolArchive -Name $toolName -FromGitHub -Confirm:$false
                                Show-UDToast -Message "Stored the $toolLabel archive ($($stored.SizeKB) KB)."
                                Sync-UDElement -Id 'toolArchiveTable'
                            }
                            catch {
                                Show-UDToast -Message "The $toolLabel archive was not stored: $($_.Exception.Message)" -Duration 12000
                            }
                        }
                        New-UDUpload -Id "toolArchiveUpload-$toolName" -Text 'Upload zip' -Accept '.zip' -HideUploadedFileName -OnUpload {
                            # PSU saves the upload to a temporary file; the base64 body is the fallback when it does not.
                            $uploadPath = [string]$EventData.FileName
                            $decoded = $null
                            try {
                                if (-not $uploadPath -or -not (Test-Path -LiteralPath $uploadPath -PathType Leaf)) {
                                    $decoded = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "SqlWizardUpload-$([guid]::NewGuid().ToString('N')).zip"
                                    [System.IO.File]::WriteAllBytes($decoded, [System.Convert]::FromBase64String(($Body | ConvertFrom-Json).data))
                                    $uploadPath = $decoded
                                }
                                $stored = Save-SqlWizardAppToolArchive -Name $toolName -Path $uploadPath -Confirm:$false
                                Show-UDToast -Message "Stored the uploaded $toolLabel archive ($($stored.SizeKB) KB)."
                                Sync-UDElement -Id 'toolArchiveTable'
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
                    }
                }
            )
        }
    }
}
