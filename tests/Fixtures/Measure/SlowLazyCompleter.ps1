# Trusted lazy fixture for Measure-Completer. The top-level sleep makes the
# load measurably longer than the call, the marker tells the completer of one
# load from another's, and one call registers two targets, so loading one
# target activates its sibling. The test supplies $CompleterMeasureCalls.

Start-Sleep -Milliseconds 120

$loadMarker = [guid]::NewGuid().ToString()
$CompleterMeasureCalls.Add([pscustomobject] @{ Target = 'measurelazy-load'; Marker = $loadMarker })

Register-ArgumentCompleter -Native -CommandName 'measurelazy', 'measurelazy2' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    $CompleterMeasureCalls.Add([pscustomobject] @{ Target = 'measurelazy'; Marker = $loadMarker; Word = $wordToComplete; Cursor = $cursorPosition; Command = $commandAst.Extent.Text })

    'lazy-one', 'lazy-two'
}
