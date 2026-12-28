function Import-SqlWizardAppResultFile {
    <#
    .SYNOPSIS
        Checks and applies an uploaded file of a run host, a check result or an inventory.

    .DESCRIPTION
        Called from the upload dialog on Customer > Requests and Customer >
        Inventory (phase 2 plan P56); the user comes from the app's $User and
        $Roles, never from a parameter. Reads the format of the file and
        hands an inventory (SqlWizardInventory/1) to Import-SqlWizardInventory
        and anything else to Import-SqlWizardPrerequisiteResult, which also
        explains a file it does not know. Returns the import with its Kind,
        CheckResult or Inventory; a refused file changes nothing (spec V3).

    .PARAMETER Content
        Text of the uploaded file, at most 1 MB.

    .PARAMETER FileName
        Name of the uploaded file, shown with the result and stored when accepted.

    .EXAMPLE
        Import-SqlWizardAppResultFile -Content (Get-Content -LiteralPath $path -Raw) -FileName 'inventory-20261228-101530.json'

        Returns the checks and, when accepted, what changed.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $Content,

        [Parameter()]
        [ValidateLength(1, 260)]
        [string]
        $FileName = 'result.json'
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    # Only the format decides; the import itself checks everything else.
    $isInventory = $Content.Length -le 1MB -and $Content -match '"format"\s*:\s*"SqlWizardInventory/1"'
    if ($isInventory) {
        Import-SqlWizardInventory -Context $context -Content $Content -FileName $FileName
    }
    else {
        Import-SqlWizardPrerequisiteResult -Context $context -Content $Content -FileName $FileName
    }
}
