$ErrorActionPreference = 'Stop'

Add-Type -Path (Join-Path $PSScriptRoot '..\src\OrderLookup.cs')

$shipped = 'Fictional order DEMO 104 has shipped and is expected on Friday.'
$delivered = 'Fictional order DEMO 205 was delivered on Monday.'
$notFound = 'That fictional order was not found.'
$cases = @(
    @{ Input = 'DEMO-104'; Expected = $shipped }
    @{ Input = 'DEMO 104'; Expected = $shipped }
    @{ Input = 'demo one O four'; Expected = $shipped }
    @{ Input = 'DEMO ONE OH FOUR'; Expected = $shipped }
    @{ Input = 'demo one zero four'; Expected = $shipped }
    @{ Input = 'demo 1 oh 4'; Expected = $shipped }
    @{ Input = 'DEMO 1 0 4'; Expected = $shipped }
    @{ Input = '104'; Expected = $shipped }
    @{ Input = 'DEMO-205'; Expected = $delivered }
    @{ Input = 'demo two oh five'; Expected = $delivered }
    @{ Input = '205'; Expected = $delivered }
    @{ Input = 'DEMO 999'; Expected = $notFound }
    @{ Input = 'DEMO 1045'; Expected = $notFound }
    @{ Input = 'not order demo 104'; Expected = $notFound }
    @{ Input = ''; Expected = $notFound }
)

foreach ($case in $cases) {
    $actual = [OrderLookup]::Lookup($case.Input)
    if ($actual -cne $case.Expected) {
        throw "Unexpected result for '$($case.Input)': $actual"
    }
}

Write-Output "Passed $($cases.Count) order lookup cases."
