---
document type: cmdlet
external help file: CompleterActions-Help.xml
HelpUri: https://github.com/tstager/CompleterActions/blob/main/src/docs/CompleterActions/Import-CompleterScript.md
Locale: en-US
Module Name: CompleterActions
ms.date: 09/10/2026
PlatyPS schema version: 2024-05-01
title: Import-CompleterScript
---

# Import-CompleterScript

## SYNOPSIS

Imports self-contained completer scripts into registration input objects.

## SYNTAX

### Path (Default)

```PowerShell
Import-CompleterScript [-Path] <string[]> [-Trusted] [<CommonParameters>]
```

### LiteralPath

```PowerShell
Import-CompleterScript -LiteralPath <string[]> [-Trusted] [<CommonParameters>]
```

## DESCRIPTION

Parses and validates one or more completer scripts, executes them inside a
temporary module that shadows `Register-ArgumentCompleter`, and emits objects
that can be piped directly to `Register-Completer -InputObject`.

The command has two tiers. The strict tier is the default: it validates the
script against a closed grammar before executing it, rejects every unsupported
construct with the same findings `Test-CompleterScript` reports, and avoids
mutating the live runtime completer tables during import. The script is read
once and the validated text is the text that runs, so a save after the check
cannot change what executes. The trusted tier, selected with `-Trusted`, skips
the grammar and dot-sources the script as-is inside the same capture module, so
use it only for scripts you wrote or reviewed. Imported script blocks preserve
the temporary module context that
contains any helper functions and script-scope state defined by the source
script under either tier, and they keep the script as their source file, so
`$PSScriptRoot` and `$PSCommandPath` inside a completer name the script's
directory and path exactly as they do when the script is dot-sourced.

## COMPATIBLE COMPLETER SCRIPT SPECIFICATION

Write standalone completer scripts to this specification if you want them to
remain importable through the strict tier without redesign. Run
`Test-CompleterScript` to check a script against it:

- Keep the script self-contained. Do not dot-source other scripts, and do not
  use `#requires -Modules`, `#requires -Assembly`, `using module`, or
  `using assembly`; they load code when the script is dot-sourced.
- Keep script scope limited to:
  - `Set-StrictMode`
  - function definitions without the `global:` qualifier, which would change
    the caller's function table at import time
  - importer-safe `if` statements
  - script-scope `Register-ArgumentCompleter` calls
- Do not use top-level assignments, loops, `try`/`catch`, alias bootstrap,
  cache initialization, generated completion loading, or external command
  execution.
- Register completers directly with the built-in
  `Register-ArgumentCompleter`; do not wrap registration in custom helper
  functions.
- Use only these `Register-ArgumentCompleter` parameters:
  - `-CommandName`
  - `-ParameterName`
  - bare `-Native`
  - `-ScriptBlock`
- Use explicit parameter names only. Positional registration arguments and
  argument splatting are not supported.
- Name each parameter once, and give `-CommandName`, `-ParameterName`, and
  `-ScriptBlock` a value. PowerShell cannot bind a repeated parameter or one
  left without its value.
- Keep target metadata literal:
  - `-CommandName` may be a single literal string, a literal string array, or
    a literal `@('name', 'name.exe')` array expression
  - `-ParameterName` takes one literal string, because
    `Register-ArgumentCompleter` binds a single parameter name; register each
    parameter with its own call
  - and every name must be non-empty: an empty or blank name cannot be bound
    or imported
- Keep `-ScriptBlock` literal.
- Keep `Register-ArgumentCompleter` calls at script scope, not inside nested
  functions or nested script blocks.
- Move alias bootstrap, cache initialization, generated completion loading, and
  other setup into lazy, idempotent helper paths reached from the registered
  completion script block.

## EXAMPLES

### EXAMPLE 1

```PowerShell
Import-CompleterScript -Path .\7z_completer.ps1 |
    Register-Completer -PassThru
```

Imports a supported completer script and registers the imported definitions
through the module's managed registration API.

### EXAMPLE 2

```PowerShell
Register-ArgumentCompleter -Native -CommandName @('tool', 'tool.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    Complete-Tool -WordToComplete $wordToComplete -CommandAst $commandAst -CursorPosition $cursorPosition
}
```

This is the preferred registration shape for an import-compatible native
completer. Keep setup logic in helper functions that run from `Complete-Tool`
rather than at script scope.

### EXAMPLE 3

```PowerShell
Import-CompleterScript -Path .\git_completer.ps1 -Trusted |
    Register-Completer
```

Imports a completer script you own without validating it against the strict
grammar, then registers it. The imported records carry `Trusted` set to
`$true`.

## PARAMETERS

### -LiteralPath

One or more literal paths to completer script files. Wildcards are not expanded.

```yaml
Type: System.String[]
DefaultValue: ''
SupportsWildcards: false
Aliases:
- PSPath
ParameterSets:
- Name: LiteralPath
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: true
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Path

One or more paths to completer script files. Wildcards are supported.

```yaml
Type: System.String[]
DefaultValue: ''
SupportsWildcards: false
Aliases:
- FullName
ParameterSets:
- Name: Path
  Position: 0
  IsRequired: true
  ValueFromPipeline: true
  ValueFromPipelineByPropertyName: true
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Trusted

Skips the strict grammar validation and dot-sources the script as-is inside the
capture module. Everything at script scope runs at import time, exactly as it
would when the script is dot-sourced from a profile. The emitted records carry
`Trusted` set to `$true`.

A `Register-ArgumentCompleter -CommandName <name> -ScriptBlock <block>` call
without `-Native` is imported as one native registration per name, as
PowerShell stores it, so a script in the shape `gh`, `kubectl`, and `docker`
print imports. A script that registers a completer for a parameter of every
command, with `-ParameterName` and no `-CommandName`, or a native fallback
completer, with `-NativeFallback`, fails with an error that names the form,
because CompleterActions does not manage either.

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### CommonParameters

This cmdlet supports the common parameters: -Debug, -ErrorAction, -ErrorVariable,
-InformationAction, -InformationVariable, -OutBuffer, -OutVariable, -PipelineVariable,
-ProgressAction, -Verbose, -WarningAction, and -WarningVariable. For more information, see
[about_CommonParameters](https://go.microsoft.com/fwlink/?LinkID=113216).

## INPUTS

### System.String[]

## OUTPUTS

### CompleterActions.ImportedCompleterRegistration

Returns `CompleterActions.ImportedCompleterRegistration` records compatible with
`Register-Completer -InputObject`. The `Trusted` property records
which tier produced the record.

## NOTES

Importer compatibility and runtime correctness are both required for future
standalone completer scripts. Check the script with `Test-CompleterScript`,
then verify the real completion behavior with `Test-CompleterRegistration` in
a `pwsh -NoProfile` session before treating a completer as complete.

## RELATED LINKS
