---
document type: cmdlet
external help file: CompleterActions-Help.xml
HelpUri: https://github.com/tstager/CompleterActions/blob/main/src/docs/CompleterActions/Register-Completer.md
Locale: en-US
Module Name: CompleterActions
ms.date: 09/11/2026
PlatyPS schema version: 2024-05-01
title: Register-Completer
---

# Register-Completer

## SYNOPSIS

Registers a managed PowerShell argument completer.

## SYNTAX

### CommandParameter (Default)

```PowerShell
Register-Completer -CommandName <string[]> -ParameterName <string[]>
 -ScriptBlock <scriptblock> [-Force] [-PassThru] [-WhatIf] [-Confirm] [<CommonParameters>]
```

### Generator

```PowerShell
Register-Completer -CommandName <string[]> -FromGenerator <string> [-Force] [-PassThru] [-WhatIf]
 [-Confirm] [<CommonParameters>]
```

### InputObject

```PowerShell
Register-Completer -InputObject <psobject[]> [-Force] [-PassThru] [-WhatIf] [-Confirm]
 [<CommonParameters>]
```

### LazyLiteralPath

```PowerShell
Register-Completer -LiteralPath <string> -Lazy [-CommandName <string[]>]
 [-ParameterName <string[]>] [-Native] [-Trusted] [-Force] [-PassThru] [-WhatIf] [-Confirm]
 [<CommonParameters>]
```

### LazyPath

```PowerShell
Register-Completer -Path <string> -Lazy [-CommandName <string[]>] [-ParameterName <string[]>]
 [-Native] [-Trusted] [-Force] [-PassThru] [-WhatIf] [-Confirm] [<CommonParameters>]
```

### Native

```PowerShell
Register-Completer -CommandName <string[]> -Native -ScriptBlock <scriptblock> [-Force]
 [-PassThru] [-WhatIf] [-Confirm] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Registers native or command-parameter argument completers with
`Register-ArgumentCompleter` and records the registrations in the module's
managed state. Existing managed or runtime registrations are preserved unless
you use `-Force` to replace them. The one exception is a script block from a
new instance of the module that registered a live managed record, which
replaces that record without `-Force`, as described below.

Registering the same completer again for a target that is already managed is a
no-op that returns the managed record, but only while that record is live,
which means the runtime still holds the very script block the module
registered. When the runtime registration was replaced or removed outside this
module, even by a script block with the same text, the managed record is stale
and the command fails until you reconcile it with `-Force`.

The script block you register is the same completer as the managed record's
when it is that very script block, or when its text is exactly the same,
compared case sensitively, and it is bound to the same context. For the
records `Import-CompleterScript` emits, the context is the script file and its
tier, so importing and registering the same script again stays a no-op. The
module recognises an imported script block as one of the very script block
objects `Import-CompleterScript` emitted for that script under that tier. A
`ScriptPath`, `SourcePath`, or `ImportModule` property on an input object does
not vouch for its script block, and neither does binding a new script block
to the capture module, so any other script block, a closure of an imported
one included, is compared by its own context. Only the completer's own text is
compared, so after you edit other code in the script, such as a value it sets
at the top, register it again with `-Force` to pick up the change. Script paths
compare the way the file system does: ignoring case on Windows and macOS, and
case sensitively elsewhere, where two paths that differ only in case are two
scripts. For any other script block, the context is the file that defines it
and the module instance the block is bound to. A closure created with
`GetNewClosure()` is bound to a module of its own, so a second closure is a
different completer even when its text is identical, and replacing the first
one needs `-Force`.

A script block bound to a different instance of a module with the same name,
as after `Import-Module -Force` or from a second `New-Module` with that name, is
not the same completer, because the new instance holds its own state, but it
comes from the module that owns the managed record. While that record is
live, and when the block's text, compared case sensitively, the file that
defines it, its `ScriptPath`, and its tier all equal the managed record's, it
replaces the managed record and the runtime script block without `-Force`, so
completion runs in the module that is loaded now. That holds even when the
module is imported again with the same arguments: the registration replaces
the record instead of being a no-op, and `-PassThru` returns the new record. A
script block from a module with another name, or one that differs in text,
file, `ScriptPath`, or tier, still needs `-Force`, and so does any registration
over a stale record or a `Failed` lazy record.

A target is its kind and its runtime key, the name PowerShell stores the
completer under, compared ordinally ignoring case as PowerShell compares it. A
native command whose name contains a colon, such as an alias named
`Get-Thing:Name`, is therefore a separate target from the parameter target
`Get-Thing` / `Name`, although the two share a key, and so are two names that
the key's lowercasing merges, such as one spelled with the Kelvin sign
(U+212A) and one with the letter K. Each target is updated transactionally:
if the runtime or managed write fails, the previous runtime and managed state are
restored and any rollback failure is reported alongside the original error.
With `-FromGenerator` the targets of one call are one transaction instead, as
described below. The command supports array inputs for command and parameter targets, and it can
also accept pipeline `InputObject` values that describe the target and expose a
`ScriptBlock` property.

With `-Path` or `-LiteralPath` and `-Lazy` the command registers a completer
script without running it. The runtime entry for each target is a small stub
that imports the script through `Import-CompleterScript` on the first tab
press, replaces itself with the real completer, and delegates that first call
to it. The managed record reports `State` `Pending` until then and `Active`
afterwards. Under the default strict tier the targets are read from the
script's literal `Register-ArgumentCompleter` arguments, so the script is
parsed but never executed at registration time. The strict grammar runs on
that parse, so a script that fails it is refused with one line per finding
before anything is registered, under `-WhatIf` too; it runs again when the
script loads, and a script that no longer conforms by then moves to `Failed`.
With `-Trusted` the script is dot-sourced as-is on first use and cannot be
parsed safely, so the targets must be supplied with `-CommandName` and
`-Native` or `-ParameterName`. Registering the script lazily again under the
same tier is a no-op while the managed record is `Pending` for that script or
holds a script block `Import-CompleterScript` emitted for that script under
that tier; over any other record, one that only names the script's path
included, it needs `-Force`.

If the script fails to load on the first tab press, the press returns no
completions, the runtime entry is removed so the completion engine's default
completion applies exactly as with no completer registered, and the managed
record moves to `State` `Failed` with the error message in `LoadError`. A
trusted script that replaced or removed the managed record for its own target
before it failed, for example with `Register-Completer -Force` or
`Unregister-Completer`, keeps that newer state, and no failure is recorded.
Nothing is written to the host. Registering the same target again with `-Force`
retries the load, or use `Reset-Completer`. Lazy loading runs entirely inside
the ordinary completer call; it never hooks key handlers, replaces
`TabExpansion2`, or changes PSReadLine options.

With `-FromGenerator` the command registers the PowerShell completion script a
tool prints, such as the output of `rustup completions powershell`. It runs the
program once, checks the text it printed, runs that text once in a capture
module, and registers the native completers `-CommandName` names. Every target
is checked before any is written and the targets are written together, so when
one cannot be registered none is, and a failed write restores every target of
the call. The records are `Active` and `Managed`, with `Trusted` `True`, no
`ScriptPath`, the capture module as `ImportModule`, and the `-FromGenerator`
string as `Generator`. A target whose live record carries the same `Generator`
and a completer with exactly the same text is left as it is, so running the
same line twice, as a profile dot-sourced twice does, is a no-op; the generator
still runs, because its output is what is compared. Any other registration over
an existing one needs `-Force`: a changed completer text after the tool was
upgraded, another generator string, a record that is not a generator's, a stale
record, or an entry made outside this module.

The text a generator prints is trusted code. `-FromGenerator` runs the program
you name, once, then runs the PowerShell it printed with your session's full
rights, before any record exists. It is the trust of the usual profile line
`<tool> completion powershell | Out-String | Invoke-Expression`. As for that
line, the execution policy does not apply to the text, which runs as a script
block and is never a file, and the strict grammar is never applied. The checks
are guard rails against accidents, not a sandbox. The checks of the printed
text catch the wrong shell's output, text that is not PowerShell, and the known
ways a completion script replaces PowerShell's entry points; the neutralised
commands catch the known session-altering commands when they are called by
their plain names. Neither stops code that means to get past them, and these
get past them: a module-qualified call, such as
`PSReadLine\Set-PSReadLineOption` or
`Microsoft.PowerShell.Core\Register-ArgumentCompleter`, which writes the live
completer table while the text runs and leaves the entry there even when the
call then fails; a call through `& (Get-Command ... -CommandType Cmdlet)`, a
.NET call such as `[Microsoft.PowerShell.PSConsoleReadLine]::SetKeyHandler`, or
the function and variable drives (`Set-Item Function:global:x`); a `$global:`
assignment, `Set-Variable -Scope Global`, and `Set-Alias` or `New-Alias` with a
numeric scope (`-Scope 1` from the text's top level is the global scope); any
text the script runs through `Invoke-Expression`, which skips every check of the
printed text, so a labeled `break` or `continue` there that names a loop of the
caller leaves `Register-Completer` with no error and no output and registers
nothing, and any program it starts, which is found by ordinary command lookup
and runs without the output limit, the deadline, or closed standard input; a
labeled `break` or `continue` in a function or script block that the text
defines in a loop with that label but calls after the loop has ended, which the
checks pass, as they cannot tell that call from one inside the loop, and which
leaves `Register-Completer` in the same way; files, the registry, the network,
processes, and environment variables, apart from the restore described under
`-FromGenerator`; and whatever the completer does at each tab press later. What
the text and the capture do in constrained language mode was not verified.

## EXAMPLES

### EXAMPLE 1

```PowerShell
Register-Completer -CommandName demoexe -Native -ScriptBlock $nativeScriptBlock
```

Registers a native completer for `demoexe` with a script block that is already
in memory.

### EXAMPLE 2

```PowerShell
Register-Completer -Path .\git_completer.ps1 -Lazy -PassThru
```

Reads the targets from the script's `Register-ArgumentCompleter` calls,
registers a stub for each of them, and returns the `Pending` records. The
script runs the first time tab completion is requested for one of its targets.

### EXAMPLE 3

```PowerShell
Register-Completer -Path .\git_completer.ps1 -Lazy -Trusted -CommandName git, git.exe -Native
```

Registers a script that needs the trusted tier lazily. The targets are named
explicitly because a trusted script is not parsed.

### EXAMPLE 4

```PowerShell
Get-Completer -State Failed | Reset-Completer
```

Retries every lazy registration whose script failed to load, after the scripts
have been fixed.

### EXAMPLE 5

```PowerShell
Register-Completer -CommandName rustup -FromGenerator 'rustup completions powershell'
```

Runs `rustup` once, runs the completion script it prints in a capture module,
and registers its native completer for `rustup` as a managed, trusted record.

### EXAMPLE 6

```PowerShell
Register-Completer -CommandName gh -FromGenerator 'gh completion -s powershell' -PassThru |
    Format-List CommandName, State, Trusted, Generator
```

Registers the completion script `gh` prints and shows the record. The script
keeps its completer in a variable, registers it without `-Native`, and calls
two helper functions it defines. The completer is registered as native, as
PowerShell stores that form, and finds the helpers in the capture module at
each tab press. Running the same line again in the session, as a profile
dot-sourced twice does, is a no-op while `gh` prints the same completer; after
an upgrade that changes it, add `-Force`.

## PARAMETERS

### -CommandName

Specifies one or more command names whose completers should be registered.
With `-Lazy` the parameter names the targets the script owns; it is required
with `-Trusted` and optional under the strict tier, where every name given must
be one the script registers. With `-FromGenerator` it is required and names the
native targets to register: the printed script must register each of them
natively, a name given twice is registered once, and each record carries the
name as given. The script's other registrations are not registered, and
`-Verbose` names each of them. No `.exe` twin is added: a completer for
`rustup` also answers `rustup.exe` and a full path, but one for `gh.exe` does
not answer `gh`, so `-CommandName gh, gh.exe` fails for a script that registers
`gh`.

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
  ValueFromPipelineByPropertyName: true
  ValueFromRemainingArguments: false
- Name: Generator
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
- Name: Native
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: true
  ValueFromRemainingArguments: false
- Name: LazyPath
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
- Name: LazyLiteralPath
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Confirm

Prompts you for confirmation before running the cmdlet.

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: ''
SupportsWildcards: false
Aliases:
- cf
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

### -Force

Replaces an existing managed or runtime registration for the same target with
the new completer, including a stale managed record whose live runtime value
was changed outside this module and a `Failed` lazy record whose load should be
retried; `Reset-Completer` retries that load without registering it again.
A script block from a new instance of the module that registered a live
managed record replaces it without `-Force`; see the description. With
`-FromGenerator`, `-Force` replaces every target the call names, a record from
the same generator with the same completer text included.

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

### -FromGenerator

A command that prints a PowerShell completion script, such as
`rustup completions powershell` or `gh completion -s powershell`. The string is
parsed as PowerShell and must be one program followed by literal arguments:
bare words, quoted strings without variables, numbers, and parameter tokens
without an attached argument. A leading `&` allows a quoted program path.
Nothing in it is expanded, and a relative path in an argument resolves against
the temporary directory, where the program runs.

The program is resolved as an application only, so no function, alias, or
script of that name runs; on Windows it must be a console `.exe` or an app
execution alias for one. A tool whose name resolves to a `.cmd`, `.bat`, or
`.ps1` shim first, such as `npm`, `pnpm`, or `code`, cannot be named; name the
console `.exe` the shim starts, when there is one. The program runs once,
without a shell, with standard input closed, the temporary directory as its
working directory, `NO_COLOR=1`, and a 5-second deadline. The call fails when
the program cannot be started, is still running at the deadline, leaves a
process holding its output, exits with a code other than 0, or writes more than
1048576 bytes, or nothing but blank text, to standard output. Standard error is
never the script: a failure quotes its first lines, and a run that succeeds
with standard error gives one warning.

Before any of it runs, the printed text is refused when it does not parse,
defines a function or filter named `TabExpansion` or `TabExpansion2`, defines a
`global:` function, calls neither `Register-ArgumentCompleter` nor
`Invoke-Expression`, or holds a `break` or `continue` whose label no loop or
`switch` around it in the text defines, or whose label is not a literal name,
which would end or skip a loop of the caller without an error. A loop is around
a statement in its body, not in its header, and a `switch` anywhere but in its
condition, as only there does PowerShell take the jump. The text then
runs once, as one script block dot-sourced in a new capture module, with the
`Stop` error preference, so any error fails the call; the preference is
read-only there, so a text that assigns `$ErrorActionPreference` at its top
level fails too. An `exit`, or an unlabeled `break` or `continue` at its top
level, ends the text there, and what it registered before is captured. In that
module `Register-ArgumentCompleter` records each registration instead of writing
it, and `Set-PSReadLineKeyHandler`, `Remove-PSReadLineKeyHandler`,
`Set-PSReadLineOption`, `Import-Module`, and `Set-Alias` or `New-Alias` with
`-Scope Global` do nothing, with one warning for each of them called. Afterwards
the recorder, those commands, and the `Stop` preference are removed from the
module, so the captured completers run under the session's preference and reach
the real commands at each tab press. When the text fails, the process
environment variables it set or removed are put back as they were; anything else
it did stays. The script must register at least one completer.

Under `-WhatIf` the program does not run, so the targets it would register are
unknown until it runs; a string or a program that would be refused is refused
under `-WhatIf` too.

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: Generator
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -InputObject

Supplies one or more objects that describe completer targets. Input objects
must expose `CommandName` with `IsNative`/`Native` or `ParameterName`, or a
`Key`, `RegistrationKey`, or `RuntimeKey` together with `IsNative`/`Native`,
and must expose a `ScriptBlock` property whose value is a script block. A key
without a native indicator is rejected; keys are output-only identifiers and
are never classified by their shape. `ScriptPath` or
`SourcePath` and `Trusted` properties, such as those on `Import-CompleterScript`
records, are carried onto the managed record. `IsNative`, `Native`, and
`Trusted` take a Boolean or switch value, a number, where zero is `False`, or
the text `True` or `False` in any letter case, with or without white space
around it, as `Export-Csv` writes a Boolean. A null value, or text that is
empty or only white space, counts as `False`. Any other text, a collection
such as an array, even one that holds a single value, and any other kind of
object are rejected.
An `ImportModule` property is ignored: the managed record's `ImportModule` is
the capture module `Import-CompleterScript` ran the script in, and only for a
script block the import emitted. `CommandName`, or `RuntimeKey`, names the
target exactly. `Key` and `RegistrationKey` are folded to lowercase, so an
object that has only one of them names the target whose runtime key is that
key, apart from letter case, whether or not it is registered. Such an object
is rejected while a registered target of its kind has the key under a name
that the lowercasing merged into it, such as a name spelled with the Kelvin
sign (U+212A) for a key spelled with the letter k. A generator's record from
`Get-Completer` is not carried as trusted: with `-Force` it is replaced by the
record built from its script block, which is no generator's, so its
`Generator` is empty and `Trusted` is `False`. Without `-Force`, a generator's
record whose script block is still the target's live completer is kept as it
is.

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

### -Lazy

Registers a stub for each target of the script instead of running the script
now. The script is imported on the first tab press for any of its targets.
Under the strict tier the script is checked against the grammar before any
stub is registered.

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: LazyPath
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
- Name: LazyLiteralPath
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -LiteralPath

The literal path to one completer script file to register lazily. Wildcards
are not expanded.

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: LazyLiteralPath
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Native

Registers native completers for the commands instead of parameter completers.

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
  ValueFromPipelineByPropertyName: true
  ValueFromRemainingArguments: false
- Name: LazyPath
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
- Name: LazyLiteralPath
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -ParameterName

Specifies one or more parameter names for command-parameter completer
registrations.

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
  ValueFromPipelineByPropertyName: true
  ValueFromRemainingArguments: false
- Name: LazyPath
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
- Name: LazyLiteralPath
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -PassThru

Returns the managed registration records that were created or reused. A
reused record keeps its own `ScriptPath` and `Trusted` values; those of the
input are not applied to it. With `-FromGenerator` the records are written in
`-CommandName` order, and a target that was already registered from the same
generator with the same completer text returns its existing record.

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

### -Path

The path to one completer script file to register lazily. Wildcards are
supported but must resolve to a single file.

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: true
Aliases: []
ParameterSets:
- Name: LazyPath
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -ScriptBlock

Provides the completer script block to register. When multiple targets are
supplied through arrays, the same script block is reused for each target.

```yaml
Type: System.Management.Automation.ScriptBlock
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

### -Trusted

Imports the script through the trusted tier on first use, dot-sourcing it
as-is without the strict grammar. The targets must be supplied with
`-CommandName` and `-Native` or `-ParameterName` because a trusted script is
not parsed. The default is the strict tier, which validates the script against
the grammar when it is registered and again when it loads.

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: LazyPath
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
- Name: LazyLiteralPath
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -WhatIf

Runs the command in a mode that only reports what would happen without performing the actions.

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: ''
SupportsWildcards: false
Aliases:
- wi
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

### System.Object[]

### System.String[]

### System.Management.Automation.SwitchParameter

## OUTPUTS

### CompleterActions.CompleterRegistration

When -PassThru is used, returns `CompleterActions.CompleterRegistration`
records. Lazy registrations carry `State` `Pending`, the `ScriptPath` they
load, and `Trusted`. Registrations from `-FromGenerator` carry the generator
string in `Generator`, which is empty on every other record.

## NOTES

## RELATED LINKS

[Get-Completer](Get-Completer.md)

[Import-CompleterScript](Import-CompleterScript.md)

[Test-CompleterScript](Test-CompleterScript.md)
