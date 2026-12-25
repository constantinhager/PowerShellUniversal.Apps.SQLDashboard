function Get-SqlWizardSigningSecret {
    <#
    .SYNOPSIS
        Reads a signing key from PSU's secret vault.

    .DESCRIPTION
        Phase 2 plan P24: returns the Base64 text of a signing key that
        Set-SqlWizardSigningSecret stored, for checking the signature of an
        uploaded result. PSU hands vault secrets to scripts and apps in
        more than one way, so the function tries in turn the Secret scope
        variable ($Secret:<name>), Get-PSUVariable, and SecretManagement's
        Get-Secret in the configured vault, and returns the first value it
        gets. A credential or a secure string is turned into its plain text
        in memory only. With -Diagnose it returns instead one line per way
        of reading, saying what came back without the value, for the error
        message of Set-SqlWizardSigningSecret.

    .PARAMETER Name
        Name of the secret variable, such as SqlWizardSigningKey_7C2E91.

    .PARAMETER Vault
        Vault for SecretManagement's Get-Secret; the setting
        SqlInstallWizard.SigningKey.Vault by default.

    .PARAMETER Expected
        With -Diagnose, the value that was stored, to say whether each way
        of reading returned it; it never appears in the output.

    .PARAMETER Diagnose
        Returns one line per way of reading instead of the value.

    .EXAMPLE
        $key = Get-SqlWizardSigningSecret -Name 'SqlWizardSigningKey_7C2E91'

        Returns the key for an HMAC check.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [ValidatePattern('^SqlWizardSigningKey_[0-9A-F]{6}$')]
        [string]
        $Name,

        [Parameter()]
        [string]
        $Vault = (Get-PSFConfigValue -FullName 'SqlInstallWizard.SigningKey.Vault'),

        [Parameter()]
        [string]
        $Expected,

        [Parameter()]
        [switch]
        $Diagnose
    )

    $vaultName = $Vault
    $toText = {
        param ($Value)
        if ($Value -is [System.Management.Automation.PSVariable]) {
            $Value = $Value.Value
        }
        if ($Value -is [pscredential]) {
            return $Value.GetNetworkCredential().Password
        }
        if ($Value -is [securestring]) {
            return [pscredential]::new('key', $Value).GetNetworkCredential().Password
        }
        if ($null -eq $Value) {
            return ''
        }
        [string]$Value
    }
    # The name matches the pattern above, so it is safe inside the expression.
    $readers = [ordered]@{
        'Secret variable'  = { & ([scriptblock]::Create('$Secret:' + $Name)) }
        'Get-PSUVariable'  = { Get-PSUVariable -Name $Name -ValueOnly -ErrorAction Stop }
        'SecretManagement' = {
            if (-not (Get-Command -Name 'Get-Secret' -ErrorAction SilentlyContinue)) {
                throw 'Get-Secret is not available'
            }
            Get-Secret -Name $Name -Vault $vaultName -ErrorAction Stop
        }
    }
    foreach ($reader in $readers.Keys) {
        try {
            $raw = & $readers[$reader]
            $text = & $toText $raw
            if ($Diagnose) {
                $kind = if ($null -eq $raw) { 'nothing' } else { "a $($raw.GetType().Name)" }
                "$($reader): $kind$(if ($text) { if ($text -ceq $Expected) { ', the stored value' } else { ', another value' } })"
            }
            elseif ($text) {
                return $text
            }
        }
        catch {
            if ($Diagnose) {
                "$($reader): error, $($_.Exception.Message)"
            }
        }
    }
    if (-not $Diagnose) {
        throw [System.Management.Automation.ItemNotFoundException]::new("PSU returned no value for the secret $Name.")
    }
}
