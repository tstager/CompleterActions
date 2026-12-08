# Trusted lazy fixture for Measure-Completer that removes its own target while
# it loads, so the load leaves the target unregistered instead of Active. The
# test supplies $CompleterMeasureCalls.

Unregister-Completer -CommandName 'measureunregister' -Native -Confirm:$false

Register-ArgumentCompleter -Native -CommandName 'measureunregister' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    $CompleterMeasureCalls.Add([pscustomobject] @{ Target = 'measureunregister'; Word = $wordToComplete; Cursor = $cursorPosition; Command = $commandAst.Extent.Text })

    'never'
}
