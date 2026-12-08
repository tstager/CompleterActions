# Trusted lazy fixture for Measure-Completer that registers its own target
# again with a script block while it loads, so the load leaves the target
# Active but no longer owned by this script. The test supplies
# $CompleterMeasureCalls.

$null = Register-Completer -CommandName 'measurereregister' -Native -Force -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    $CompleterMeasureCalls.Add([pscustomobject] @{ Target = 'measurereregister'; Word = $wordToComplete; Cursor = $cursorPosition; Command = $commandAst.Extent.Text })

    'never'
}
