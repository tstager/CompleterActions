# Sample completer for a parameter of every command: -ParameterName without -CommandName.
# CompleterActions does not manage such a completer, so the trusted tier refuses it by name.

Register-ArgumentCompleter -ParameterName 'EveryCommandFixtureName' -ScriptBlock {
    param($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)

    $null = $commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters

    'every-command'
}
