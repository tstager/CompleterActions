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
The command is the innermost one around the cursor, alone: in
`echo 1; git sta` it is `git sta`. The word is what the engine passes for the
element under the cursor: a bare word's value with its escapes and quotes
removed, a quoted string's value between plain quotes of its kind, which also
closes a quote left open, a number or parameter token as typed, and the
argument of `-x:val` when the cursor is in it; between elements it is empty.
A line where the engine calls no completer fails the call before any target is
measured: no command at the cursor, the cursor on the command name, on a
variable, a splat, a parenthesised expression, a script block, or a
redirection target, and the cursor on a string that holds a variable, which
the engine evaluates first, so give the evaluated text instead. A line runs a
native target when its command is a word or quoted string whose value, file
name, or file name without extension equals the target's `CommandName`,
ignoring case, so `git.exe` and a full path to it run the `git` target; an
alias of a native command does not. It runs a parameter target when its
command equals the `CommandName`, ignoring case, or is an alias that resolves
to it from the global scope, and the completer gets the target's
`CommandName` and `ParameterName`, as the engine passes them for an alias,
other casing, or an abbreviated parameter. A line that does not run a target
fails that target only. For a parameter target, three more lines fail that
target only, where the engine as a rule calls no completer for it: a cursor on
a parameter name, such as `-Na`, `--`, or a lone `-` that is an element of the
command, where the engine completes parameter names; a cursor on a lone dash
written as a string, spaces around it aside: quoted (`"-"` or `" -"`), escaped
(`` `- ``), or attached (`-Name:-`), but not a bare or escaped dash that is an
item of an array (`a,-` or ``a,`-``), which the engine passes as the word; and
a cursor on an element after `--`, which ends the parameters, as in `-- a` or
`-Name -- b`. The exception is `--` written as the argument of the target's own
parameter, directly after it (`-Name --`) or attached to it (`-Name:--`): the
engine passes `--` to the completer, and so does `Measure-Completer`. After
another parameter (`-Other --`) it fails. With no element under the cursor, the
line is measured with the empty word, after `--` too (`-Name -- `). Lines the
engine does not complete that are measured anyway: a line with a binding
error, such as `-Name a -Name b`; a cursor in another parameter's argument or
parameter part, such as `-Other x` or `-Flag:` for the `-Name` target; the
empty word after a `--` that is not the target parameter's argument; a quoted
item of an array, such as `a,"b"`, for which the engine completes file names
instead; and, for a native target, a word after `--` that is written as a
parameter, a dash and a name (`probetool -- -x`), and a word that names a static
member, such as `[int]::MaxValue`, where the engine completes the member
instead. Around a parse error at the cursor, such as a comma with nothing before
it or a parenthesis left open, a line the engine does not complete can be
measured, and one it completes can be refused. The three dash rules look at the
tokens around the cursor, not at how the engine binds the whole line, so on a
longer line the engine can call the completer where they refuse it: for `--` or
a lone dash written as a string that it binds to a positional parameter, such
as `-Other a --` or `-Flag --` for the `-Name` target and `-Name "-"` for the
`-Other` target; for an element after a `--` attached to another parameter
(`-Other:-- -Name a`); and for an element two or more places after `--`
(`-- a b`, `-- -Name a`). A parameter completer gets the fake bound parameters
whose arguments evaluate without running code; the engine also evaluates
variables and arithmetic, which are left out. A line the static binder cannot
bind, such as one with two parameters given no argument or one positional
argument given twice, gives an empty table, where the engine passes what it
bound.

The completer runs with `$ErrorActionPreference` `Continue` whatever the
caller's preference, so a non-terminating error is counted on the record rather
than stopping the call; under a global `Stop` the engine would return no
matches. A terminating error ends the call and its message is the record's
`Error`. Neither reaches the caller's error stream or `-ErrorVariable`, but the
errors the completer raises, and those raised while an item's text is taken, are
added to `$Error` and left there; a completer ended by `throw`, or by an error a
`Stop` preference made terminating, adds two entries, where `TabExpansion2` adds
one. `-Verbose` writes each non-terminating error as
`'<RuntimeKey>' wrote an error: <message>`, and one `Measured` line per target.
Host, warning, information, and verbose output from the completer reach their
streams, as at the prompt. `-ErrorAction` applies to the command's own errors
only.

`ResultCount` is the number of items the completer wrote that PowerShell 7.7
turns into matches, an item that is itself a collection counting once.
`DiscardedCount` is the number of items PowerShell 7.7 discards: `$null`; when
the completer writes a single item, an item whose base object is `''`, whatever
its text; an item that is not a `CompletionResult` and whose text is empty, such
as `''` or an empty array; and an item whose text cannot be taken because its
`ToString()` throws, on which every engine fails the completion, so it is never
a match. Both counts are the same on every engine. A `DiscardedCount` above 0
means the completer writes items PowerShell 7.7 ignores and PowerShell 7.4 to
7.6 fail on, a `$null` or an empty item, or an item whose `ToString()` throws,
which every engine fails on; an engine that fails on an item offers nothing from
that completer when Tab is pressed. The one exception is a single item whose
base object is `''` but whose text is not empty, which PowerShell 7.4 to 7.6
complete with its text; the counts follow 7.7. When every item is discarded,
PowerShell 7.7 falls back as it does for a completer that writes nothing, for
example to file names, unless the completer writes a single `$null` or a single
item whose base object is `''`, which 7.7 takes as completed with no results. A
completer that ends in a terminating error has both counts 0, and one that is
not called has both `$null`. The matches are not on the record;
`Test-CompleterRegistration -TargetOnly` shows them. `ElapsedMilliseconds` times
the call alone with a high-resolution timer. Each target is called once, so the
first call of a completer includes the compilation the first tab press pays. A
completer that blocks, for example on `Read-Host`, blocks the command as it
blocks the prompt.

The state is read just before each target is measured, as `Get-Completer`
reports it, and is the record's `State`:

- `Active` and `Discovered`: the completer is called.
- `Conflicted`: a `Stale` or `Failed` record whose runtime entry was replaced
  outside the module. The live entry is called, as the prompt runs it.
- `Stale` with nothing in the runtime: nothing is called, and `Error` says
  there is no completer to call.
- `Failed` with nothing in the runtime: nothing is loaded or called, and
  `Error` is the record's `LoadError`, which stays unchanged.
- `Pending`: the script is loaded, as the first tab press would load it, and
  `LoadMilliseconds` times the load alone. The target and every `Pending`
  sibling of the same script become `Active`, and the target is then called.
  When the load fails, the target becomes `Failed`, nothing is called, and
  `Error` is the new `LoadError`. When a trusted script registered or removed
  its own target while it loaded, nothing is called and `Error` says the load
  did not activate the target. A sibling measured later in the same call is
  `Active` by then.

PowerShell's native fallback completer, which `Get-Completer` lists as a
`Discovered` native record on 7.6 and later, is not measured. A target that
cannot be measured, one with no registration included, is written as a
non-terminating `CompleterMeasureFailed` error,
`Failed to measure the completer '<RuntimeKey>'. <reason>`, and the command
goes on with the next target. Measuring is not a change, so the command has no
`-WhatIf`, but measuring a `Pending` target loads it. The command writes
neither the runtime completer dictionaries nor the managed table itself, and
it never touches PSReadLine.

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
number of results and of discarded items, the number of errors written, and
the terminating, load, or not-called error.

## NOTES

## RELATED LINKS

[Get-Completer](Get-Completer.md)

[Test-CompleterRegistration](Test-CompleterRegistration.md)

[Reset-Completer](Reset-Completer.md)
