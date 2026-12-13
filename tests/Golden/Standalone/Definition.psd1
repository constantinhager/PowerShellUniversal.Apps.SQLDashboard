@{
    CustomerName = 'Contoso'
    DefinitionName = 'Golden-Standalone'
    Nodes = @(
        'SQLPAY01'
        'SQLPAY02'
    )
    PackageFormat = 1
    SqlVersion = '2022'
    Topology = 'Standalone'
    Version = 1
}
