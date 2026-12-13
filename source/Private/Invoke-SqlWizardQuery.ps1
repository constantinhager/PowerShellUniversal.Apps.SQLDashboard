function Invoke-SqlWizardQuery {
    <#
    .SYNOPSIS
        Runs one parameterized SQL command on an open wizard database connection.

    .DESCRIPTION
        Runs fixed SQL text with named parameters. Every value from the wizard
        goes in through -Parameter, never into -CommandText; a parameter named
        Name is referenced as $Name in the SQL text. A $null value is passed as
        SQL NULL. Returns one object per row, a single value, or the number of
        changed rows, depending on -As.

    .PARAMETER Connection
        Open connection from Open-SqlWizardConnection. The function does not
        dispose it.

    .PARAMETER CommandText
        Fixed SQL text of the command. It may hold several statements, which
        run in order.

    .PARAMETER Parameter
        Named parameter values. Keys must be identifiers; they are bound as
        $Key in the SQL text.

    .PARAMETER Transaction
        Transaction from BeginTransaction on the same connection. Required while
        a transaction is active on the connection.

    .PARAMETER As
        Reader returns one object per row, Scalar returns the first column of
        the first row, and NonQuery returns the number of changed rows.

    .EXAMPLE
        Invoke-SqlWizardQuery -Connection $connection -CommandText 'SELECT Name FROM Customer WHERE Id = $Id;' -Parameter @{ Id = $customerId }

        Returns the customer row with the given ID.

    .OUTPUTS
        System.Management.Automation.PSCustomObject, System.Object, or System.Int32
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject], [System.Object], [int])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [System.Object]
        $Connection,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $CommandText,

        [Parameter()]
        [ValidateNotNull()]
        [System.Collections.IDictionary]
        $Parameter = @{},

        [Parameter()]
        [System.Object]
        $Transaction,

        [Parameter()]
        [ValidateSet('Reader', 'Scalar', 'NonQuery')]
        [string]
        $As = 'Reader'
    )

    $command = $Connection.CreateCommand()
    try {
        $command.CommandText = $CommandText
        if ($Transaction) {
            $command.Transaction = $Transaction
        }

        foreach ($name in $Parameter.Keys) {
            if ($name -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
                throw "Invalid SQL parameter name '$name'."
            }

            $value = $Parameter[$name]
            if ($null -eq $value) {
                $value = [System.DBNull]::Value
            }
            $null = $command.Parameters.AddWithValue("`$$name", $value)
        }

        switch ($As) {
            'Scalar' {
                $result = $command.ExecuteScalar()
                if ($result -is [System.DBNull]) {
                    $null
                }
                else {
                    $result
                }
            }
            'NonQuery' {
                $command.ExecuteNonQuery()
            }
            'Reader' {
                $reader = $command.ExecuteReader()
                try {
                    while ($reader.Read()) {
                        $row = [ordered]@{}
                        for ($index = 0; $index -lt $reader.FieldCount; $index++) {
                            $row[$reader.GetName($index)] = if ($reader.IsDBNull($index)) { $null } else { $reader.GetValue($index) }
                        }
                        [pscustomobject]$row
                    }
                }
                finally {
                    $reader.Dispose()
                }
            }
        }
    }
    finally {
        $command.Dispose()
    }
}
