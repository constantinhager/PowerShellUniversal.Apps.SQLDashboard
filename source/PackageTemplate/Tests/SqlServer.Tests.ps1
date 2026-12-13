# End-state tests of one node, run by the orchestrator after the install steps.
# Pester passes the container data as parameters; the tests use them in blocks the analyzer does not follow.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Used inside Pester blocks.')]
param (
    [Parameter(Mandatory)]
    [string]
    $ComputerName,

    [Parameter(Mandatory)]
    [string]
    $SqlInstance,

    [Parameter(Mandatory)]
    [string]
    $SqlConnection,

    [Parameter(Mandatory)]
    [string]
    $SqlVersion,

    [Parameter(Mandatory)]
    [hashtable]
    $Settings,

    [Parameter()]
    [pscredential]
    $Credential,

    [Parameter()]
    [bool]
    $TrustServerCertificate
)

Describe "SQL Server on $SqlInstance" {
    BeforeAll {
        $script:server = Connect-DbaInstance -SqlInstance $SqlConnection -TrustServerCertificate:$TrustServerCertificate -EnableException
        $script:credentialParameter = @{}
        if ($Credential) {
            $script:credentialParameter['Credential'] = $Credential
        }
    }

    It 'Runs the engine service' {
        $service = Get-DbaService -ComputerName $ComputerName -InstanceName $Settings['instanceName'] -Type Engine @script:credentialParameter -EnableException
        $service.State | Should -Be 'Running'
    }

    It 'Runs SQL Server <SqlVersion>' -TestCases @{ SqlVersion = $SqlVersion } {
        $majorVersion = @{ '2017' = 14; '2019' = 15; '2022' = 16; '2025' = 17 }
        $script:server.VersionMajor | Should -Be $majorVersion[$SqlVersion]
    }

    It 'Uses the collation <Collation>' -TestCases @{ Collation = $Settings['collation'] } {
        $script:server.Collation | Should -Be $Collation
    }

    It 'Uses the authentication mode <Mode>' -TestCases @{ Mode = $Settings['authenticationMode'] } {
        $expected = if ($Mode -eq 'Mixed') { 'Mixed' } else { 'Integrated' }
        [string]$script:server.LoginMode | Should -Be $expected
    }

    It 'Grants sysadmin to <_>' -ForEach @($Settings['sysadminGroups']) {
        $members = Get-DbaServerRoleMember -SqlInstance $script:server -ServerRole sysadmin -EnableException
        $members.Name | Should -Contain $_
    }

    It 'Limits max server memory' {
        $memory = Get-DbaSpConfigure -SqlInstance $script:server -Name MaxServerMemory -EnableException
        $memory.ConfiguredValue | Should -BeLessThan 2147483647
    }

    It 'Keeps <Count> error logs' -TestCases @{ Count = $Settings['errorLogCount'] } -Skip:($null -eq $Settings['errorLogCount']) {
        (Get-DbaErrorLogConfig -SqlInstance $script:server -EnableException).LogCount | Should -Be $Count
    }
}
