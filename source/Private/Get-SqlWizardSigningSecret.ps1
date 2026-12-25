function Get-SqlWizardSigningSecret {
    <#
    .SYNOPSIS
        Reads a signing key from PSU's secret vault.

    .DESCRIPTION
        Phase 2 plan P24: returns the Base64 text of a signing key that
        Set-SqlWizardSigningSecret stored, for checking the signature of an
        uploaded result. A secret that comes back as a credential or a
        secure string is turned into its plain text in memory only.

    .PARAMETER Name
        Name of the secret variable, such as SqlWizardSigningKey_7C2E91.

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
        $Name
    )

    $value = Get-PSUVariable -Name $Name -ValueOnly -ErrorAction Stop
    if ($value -is [pscredential]) {
        return $value.GetNetworkCredential().Password
    }
    if ($value -is [securestring]) {
        return [pscredential]::new('key', $value).GetNetworkCredential().Password
    }
    [string]$value
}
