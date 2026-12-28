function Show-SqlWizardAppResultUpload {
    <#
    .SYNOPSIS
        Draws the upload button and dialog for the files a run host writes.

    .DESCRIPTION
        Phase 2 WP17 (plan P56, mockup 9-3): Upload result on Customer >
        Requests and Upload inventory on Customer > Inventory open the same
        dialog. It takes one file after the other, a check result of
        -CheckOnly or the inventory of a run, hands each to
        Import-SqlWizardAppResultFile, which reads the format, and lists the
        outcome of every file of the dialog with Show-SqlWizardAppResultImport,
        newest first. After each upload it refreshes the given elements of
        the page. The function exists so that the click handlers, which
        PowerShell Universal runs in another runspace, can reach it as a
        module command.

    .PARAMETER Text
        Text of the button, such as Upload result or Upload inventory.

    .PARAMETER RefreshId
        IDs of the dynamic elements of the page to refresh after an upload.

    .EXAMPLE
        Show-SqlWizardAppResultUpload -Text 'Upload inventory' -RefreshId 'inventoryView'

        Draws the button; the dialog opens on a click.

    .OUTPUTS
        System.Object
    #>
    [CmdletBinding()]
    [OutputType([System.Object])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RefreshId', Justification = 'Read in the upload handler, which PowerShell Universal runs later.')]
    param (
        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $Text = 'Upload result',

        [Parameter()]
        [string[]]
        $RefreshId = @()
    )

    New-UDButton -Text $Text -Icon (New-UDIcon -Icon 'Upload') -Variant 'outlined' -Size 'small' -Style @{ textTransform = 'none' } -OnClick {
        $Session:SqlWizardResultImports = [System.Collections.Generic.List[object]]::new()
        Show-UDModal -Header { New-UDTypography -Text 'Upload results' -Variant 'h6' } -Content {
            New-UDTypography -Text 'A file the run host wrote below the run folder within the last 24 hours: results\prerequisites-<run id>.json of Install-SqlServer.ps1 -CheckOnly, or results\inventory-<run id>.json, which every run writes. Upload one file after the other.' -Variant 'body2' -Sx @{ color = 'text.secondary'; marginBottom = '12px' }
            New-UDUpload -Id 'resultFileUpload' -Text 'Choose a file' -Accept '.json' -OnUpload {
                # PSU saves the upload to a temporary file; the base64 body is the fallback when it does not.
                $uploadName = if ($EventData.Name) { [string]$EventData.Name } else { 'result.json' }
                try {
                    $uploadPath = [string]$EventData.FileName
                    $bytes = if ($uploadPath -and (Test-Path -LiteralPath $uploadPath -PathType Leaf)) { [System.IO.File]::ReadAllBytes($uploadPath) } else { [System.Convert]::FromBase64String(($Body | ConvertFrom-Json).data) }
                    $content = [System.Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF)
                    $Session:SqlWizardResultImports.Insert(0, (Import-SqlWizardAppResultFile -Content $content -FileName ([System.IO.Path]::GetFileName($uploadName))))
                }
                catch {
                    Show-UDToast -Message "The file was not read: $($_.Exception.Message)" -Duration 12000
                }
                Sync-UDElement -Id 'resultFileView'
                foreach ($id in $RefreshId) {
                    Sync-UDElement -Id $id
                }
            }
            New-UDDynamic -Id 'resultFileView' -Content {
                foreach ($import in @($Session:SqlWizardResultImports)) {
                    Show-SqlWizardAppResultImport -Import $import
                }
            }
        } -Footer {
            New-UDButton -Text 'Close' -OnClick { Hide-UDModal }
        } -FullWidth -MaxWidth 'md'
    }
}
