# Sample native fallback completer. CompleterActions does not manage such a completer, so the
# trusted tier refuses it by name, whether or not the running engine's cmdlet has -NativeFallback.

Register-ArgumentCompleter -NativeFallback -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    $null = $wordToComplete, $commandAst, $cursorPosition

    'native-fallback'
}
