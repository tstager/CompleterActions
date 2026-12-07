---
document type: cmdlet
external help file: CompleterActions-Help.xml
HelpUri: https://github.com/tstager/CompleterActions/blob/main/src/docs/CompleterActions/Measure-Completer.md
Locale: en-US
Module Name: CompleterActions
ms.date: 12/06/2026
PlatyPS schema version: 2024-05-01
title: Measure-Completer
---

# Measure-Completer

## SYNOPSIS

Calls the registered completer of each target once, the way the engine does, and reports how long it took, what it returned, and any error it raised.

## SYNTAX

### Command (Default)

```PowerShell
Measure-Completer [-CommandName] <string[]> [-InputText <string>] [-CursorPosition <int>]
 [<CommonParameters>]
```

### Native

```PowerShell
Measure-Completer -CommandName <string[]> -Native [-InputText <string>] [-CursorPosition <int>]
 [<CommonParameters>]
```

### CommandParameter

```PowerShell
Measure-Completer -CommandName <string[]> -ParameterName <string[]> [-InputText <string>]
 [-CursorPosition <int>] [<CommonParameters>]
```

### InputObject

```PowerShell
Measure-Completer -InputObject <Object[]> [-InputText <string>] [-CursorPosition <int>]
 [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,

## DESCRIPTION

Calls the completer script block in each target's live runtime entry directly,
not through `TabExpansion2`, with the arguments the completion engine would
pass for the command line, and writes one
`CompleterActions.CompleterMeasurement` record per target as soon as the
target is measured. `TabExpansion2` swallows a completer's exception, cannot
attribute a match to one target or time one, and cannot separate a lazy load
from the call.

With `-CommandName` alone, each name selects every registration
`Get-Completer` returns for that command, ignoring case, in `Get-Completer`'s
order. With `-Native`, `-ParameterName`, or piped objects, the targets are the
ones `Reset-Completer` takes; every piped object binds `-InputObject`. Targets
are measured in the order they resolve, and a target already measured in the
call is skipped, so a `Stale` or `Failed` record and its `Conflicted` twin give
one measurement.

The line is `-InputText`, or for each target `'<CommandName> '` or
`'<CommandName> -<ParameterName> '`, with the cursor at the end. It is parsed
as PowerShell and turned into the word, command, and cursor the engine passes.
A line where the engine calls no completer fails the call before any target is
measured. A line that does not run a target, and a cursor on a parameter name
for a parameter target, fail that target only. Two lines the engine does not
complete are measured anyway: a line with a binding error, such as
`-Name a -Name b`, and a cursor in another parameter's argument, such as
`-Other x` for the `-Name` target. Around a parse error at the cursor, such as
a comma with nothing before it or a parenthesis left open, a line the engine
does not complete can be measured, and one it completes can be refused. A
parameter completer gets the fake bound parameters whose arguments evaluate
without running code; the engine also evaluates variables and arithmetic,
which are left out. A line the static binder cannot bind, such as one with two
parameters given no argument or one positional argument given twice, gives an
empty table, where the engine passes what it bound.

The completer runs with `$ErrorActionPreference` `Continue` whatever the
caller's preference, so a non-terminating error is counted on the record
rather than stopping the call; under a global `Stop` the engine would return
no matches. A terminating error ends the call and its message is the record's
`Error`. Neither reaches the caller's error stream.

Measuring a `Pending` target loads its script, as the first tab press would,
and the target and every `Pending` sibling of the same script become `Active`,
or the target becomes `Failed`. A `Stale` or `Failed` target whose runtime
entry was replaced outside the module is measured through the live entry and
reported `Conflicted`. The command writes neither the runtime completer
dictionaries nor the managed table itself, and it never touches PSReadLine.

## EXAMPLES

### EXAMPLE 1

```PowerShell
Measure-Completer -CommandName git | Sort-Object ElapsedMilliseconds -Descending
```

Measures every completer registered for git and lists the slowest first.

### EXAMPLE 2

```PowerShell
Get-Completer -State Pending | Measure-Completer
```

Loads every lazy registration that has not loaded yet and reports how long
each load and first call took.

### EXAMPLE 3

```PowerShell
Measure-Completer -CommandName Invoke-Build -ParameterName Task -InputText 'Invoke-Build -Task bu -File ./x.build.ps1' -CursorPosition 21
```

Measures the `Task` completer for the word under the cursor, `bu`, rather than
the end of the line.

## PARAMETERS

### -CommandName

Specifies one or more command names. Alone, each name selects every
registration `Get-Completer` returns for the command, ignoring case; with
`-Native` or `-ParameterName` it names those targets.

```yaml
Type: System.String[]
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: Command
  Position: 0
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
- Name: Native
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
- Name: CommandParameter
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -CursorPosition

The zero-based cursor position within `InputText`. The default is the end of
the line. It needs `-InputText`, because the default line differs for each
target.

```yaml
Type: System.Int32
DefaultValue: 0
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

### -InputObject

Supplies one or more objects that describe the targets to measure, such as
records from `Get-Completer`. Every piped object binds here. Input objects
expose CommandName with IsNative/Native or ParameterName, or a Key,
RegistrationKey, or RuntimeKey together with IsNative/Native. Each object is
resolved on its own, so an object that cannot be resolved is reported and the
rest are still measured.

```yaml
Type: System.Object[]
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: InputObject
  Position: Named
  IsRequired: true
  ValueFromPipeline: true
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -InputText

The command line to measure, as typed. One line applies to every target. The
default is `'<CommandName> '` for a native target and
`'<CommandName> -<ParameterName> '` for a parameter target.

```yaml
Type: System.String
DefaultValue: ''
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

### -Native

Targets native completer registrations instead of command parameter completers.

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: False
SupportsWildcards: false
Aliases:
- IsNative
ParameterSets:
- Name: Native
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -ParameterName

Specifies one or more parameter names for command-parameter targets.

```yaml
Type: System.String[]
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: CommandParameter
  Position: Named
  IsRequired: true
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

### System.Object[]

## OUTPUTS

### CompleterActions.CompleterMeasurement

Returns one record per measured target, with the `State` before the call, the
line, cursor, and word used, the load and call times in milliseconds, the
number of results, the number of errors written, and the terminating, load, or
not-called error.

## NOTES

## RELATED LINKS

[Get-Completer](Get-Completer.md)

[Test-CompleterRegistration](Test-CompleterRegistration.md)

[Reset-Completer](Reset-Completer.md)
