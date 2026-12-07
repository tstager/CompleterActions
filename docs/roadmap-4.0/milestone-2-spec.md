# Milestone 2 specification: diagnostics and native generators (3.2.0)

Drafted: 2026-12-05, revised the same day after an independent review and the plan author's findings
Base: main at `66a71e0` (3.1.0 stable, release commit `4079460`, tag v3.1.0; the only change since the tag is `docs/roadmap-4.0.md`)
Roadmap: `docs/roadmap-4.0.md`, milestone 2, and decisions 2, 3, and 5, all locked. Milestone 3 and the parked `Import-CompleterSet -SkipHashCheck` are out of scope.
Kind: behaviour spec. It states what the module does after 3.2.0 and how a reader can tell. It does not prescribe helpers, file splits, or commit order; the plan (`docs/roadmap-4.0/milestone-2-plan.md`) does.
Status: accepted 2026-12-06; amended 2026-12-06 and 2026-12-07; the amendments were folded into the body on 2026-12-07, and section 14 records what changed. The owner answered every question of section 13 on 2026-12-06, each as recommended, and sections 1 to 12 are written to those answers and to the later rulings of section 14. The owner also chose to have the roadmap edits of section 10 made in the same commit as this spec.

Owner decisions this spec carries:

- The milestone starts now; the owner waived its trigger on 2026-12-05 by starting it.
- It has exactly two features, `Measure-Completer` and `Register-Completer -FromGenerator`. `Import-CompleterSet -SkipHashCheck` was parked on 2026-12-05.
- The first cut of `-FromGenerator` is eager: the generator runs at registration (2026-12-05).
- Generator-produced completers register in the trusted tier (decision 5).
- A preview ships before stable (decision 2).
- `AssemblyVersion` stays 3.0.0.0 for every 3.x release (`docs/roadmap-3.0/milestone-3-spec.md` line 84, confirmed by `milestone-1-spec.md` question 9).
- `Measure-Completer`'s counts follow PowerShell 7.7 on every engine, and `DiscardedCount` reports the items 7.7 discards (2026-12-06 and 2026-12-07, section 14).
- Where `Measure-Completer` can follow the engine, it does, the dash forms for a parameter target included (2026-12-07).
- Generated text whose `break` or `continue` names a label no loop in that text defines is refused before it runs, and `$ErrorActionPreference` is `Stop` and read-only while the text runs (2026-12-07).

Every claim about 3.1.0 behaviour cites the file it was read from, at `66a71e0`. Probes were taken on 2026-12-05 on the owner's machine (Windows 11 10.0.26300, PowerShell 7.7.0 from the Microsoft Store, not elevated, `pwsh -NoProfile`) against copies of the installed CompleterActions 3.1.0, whose `src` equals `66a71e0`'s: two research passes, an independent review whose probes this revision re-ran before changing a rule, and the runs of appendix A. Engine behaviour added on 2026-12-07 was probed on the installed 7.7.0 (appendix A, run 7). Section 8 says what CI has since proven on Linux and on 7.4 to 7.6.

## 1. Scope and non-goals

3.2.0 is additive.

- One command is added, `Measure-Completer`: 13 functions, no alias.
- `Register-Completer` gains one parameter set, `Generator`, with one new parameter, `-FromGenerator`. Every 3.1.0 call binds as before (appendix A, run 4).
- One public type is added, `CompleterActions.CompleterMeasurement`, with a format view. `CompleterActions.CompleterRegistration` gains one string property, `Generator`, appended after `ScriptText` (question 1).
- The set schema and the engine floor (7.4) are unchanged.
- PSReadLine neutrality holds for the module's own code: nothing it runs hooks or replaces a key handler or `TabExpansion2`, or changes a PSReadLine option. What a generated script does is section 3.10's subject.

Two things change for trusted input (section 5, question 4), both under Changed in the changelog:

| Change | Who sees it |
| --- | --- |
| `Import-CompleterScript -Trusted` records `Register-ArgumentCompleter -CommandName <name> -ScriptBlock <block>` without `-Native` as native, as the engine does | a trusted script in the cobra shape (`gh`, `kubectl`, `docker`), which 3.1.0 fails with a misleading message |
| It refuses `-NativeFallback`, and `-ParameterName` without `-CommandName`, with a text that names the form | a trusted script using either, which 3.1.0 fails with a binding message |

| Item | Kind | Section |
| --- | --- | --- |
| `Measure-Completer` | feature | 2 |
| `Register-Completer -FromGenerator` | feature | 3 |
| Generator records in the other commands | feature | 4 |
| The trusted capture's recorder | fix | 5 |
| Help, about topics, README, changelog | docs | 6 |
| Import-time non-regression | perf check | 7 |
| Linux and the older engines | platform | 8 |
| `3.2.0-preview1`, then `3.2.0` | release | 9 |

Non-goals:

- **No lazy generator.** `Generator` on the record is what a lazy form would read; it is not built here.
- **No generator in a set.** The set schema has no field for one (section 4).
- **No generator behind a `.cmd`, `.bat`, or `.ps1` shim on Windows** (question 15). The help probe's resolver refuses them, and `-FromGenerator` keeps that, so a tool whose name resolves to a shim first, such as `npm`, `pnpm`, or `code`, cannot be named. The user sees `Failed to register completers from the generator 'npm completion'. 'C:\Program Files\nodejs\npm.cmd' was not run: it is a .cmd file, which only runs through cmd.exe.`, and the help says to name the console `.exe` the shim starts, when there is one.
- **No timeout, repetition, or `-WhatIf` on `Measure-Completer`** (questions 18 to 20).
- **No parameter completers from a generator.** None of the generators surveyed registers one.
- **No strict-tier change.** The grammar already refuses a `Register-ArgumentCompleter` call with neither `-Native` nor `-ParameterName` (`src/Core/Grammar/StrictGrammar.cs` lines 608 to 611).

## 2. Measure-Completer

```text
Measure-Completer [-CommandName] <string[]> [-InputText <string>] [-CursorPosition <int>]
Measure-Completer -CommandName <string[]> -Native [-InputText <string>] [-CursorPosition <int>]
Measure-Completer -CommandName <string[]> -ParameterName <string[]> [-InputText <string>] [-CursorPosition <int>]
Measure-Completer -InputObject <object[]> [-InputText <string>] [-CursorPosition <int>]
```

Synopsis: `Calls the registered completer of each target once, the way the engine does, and reports how long it took, what it returned, and any error it raised.`

It calls the completer script block directly, not through `TabExpansion2`, because the engine swallows a completer's exception (a throwing native completer gives the directory's file names, appendix A, run 6), cannot attribute a match to one target or time one, and cannot separate a lazy load from the call. Speed is not the reason: `TabExpansion2` on an installed command with a trivial completer took 0.8 to 1.4 ms warm, a direct call 0.01 to 0.02 ms; only a name that resolves to nothing costs about 175 ms of failed lookup (run 6). Calling `TabExpansion2`, as `Test-CompleterRegistration` does (`src/Public/Test-CompleterRegistration.ps1` line 250), is not hooking it (section 10).

`Measure-Completer` touches no PSReadLine state and writes neither the runtime completer dictionaries nor the managed table; only a lazy load it triggers writes them, as the first tab press would.

### 2.1 Targets

- **`Command`, the default set** (question 2): `-CommandName` alone, position 0 (in this set only), not bound from the pipeline. Each name selects every record `Get-Completer` returns whose `CommandName` equals it, ignoring case. Names are literal; `git.exe` is another command. Under `Reset-Completer`'s sets `-CommandName` alone fails with `MissingMandatoryParameter` (appendix A, run 1), so the roadmap's exit criterion needs this set.
- **`Native`, `CommandParameter`, and `InputObject`** take the same parameters, pairing of arrays, and input shapes as on `Reset-Completer` (`src/Public/Reset-Completer.ps1` lines 93 to 108), but, as on `Get-Completer`, no parameter is bound by property name: every piped object binds `InputObject` (run 1), and `Measure-Completer` joins the test that pins this (`tests/CompleterActions.Tests.ps1` "binds every piped object to the InputObject set of \<Command\>", line 923).
- Targets are measured in the order they resolve; within one `-CommandName`, in `Get-Completer`'s order (`CompleterType`, `CommandName`, `ParameterName`). A target already measured in the call is skipped, so a Stale or Failed record and its Conflicted twin give one measurement.

### 2.2 The command line

- `-InputText` is the line, as typed. When omitted, each target gets `'<CommandName> '` (native) or `'<CommandName> -<ParameterName> '` (parameter): an empty word, the cursor at the end. An empty `-InputText` is a parameter validation error, as on `Test-CompleterRegistration`.
- `-CursorPosition` defaults to the line's length. It needs `-InputText`: alone it fails the call before any target with `Failed to measure the completer. -CursorPosition needs -InputText, because the default line differs for each target.` A value past the end fails the call with `Failed to measure the completer. CursorPosition <n> is past the end of InputText, which has <m> characters.`
- One `-InputText` applies to every target of the call.

The line becomes the arguments by these rules, checked against what the engine passes on 7.7.0 for every line of appendix A, runs 2 and 7.

1. The line is parsed as PowerShell; parse errors do not stop the derivation, as they do not stop the engine.
2. **The command** is the innermost command whose extent contains the cursor or that ends before the cursor with only spaces and tabs after it, so a command nested in a script block is found with the cursor after it (`probetool { probetool x }` at 24 passes `probetool x`). Only that command is passed (`echo 1; probetool sub ab` passes `probetool sub ab`; `probetool sub | Out-Null` passes `probetool sub`). A cursor after `;`, after `|`, or in a comment finds no command.
3. **The element** under the cursor is the argument element, other than the command name, that starts before the cursor and ends at or after it; inside an array literal (`probetool a,b`) it is the array item under the cursor, and with the cursor in the argument of a parameter with an attached argument (`-x:val`) it is that argument. There is no element at the start of an element, between elements, after the comma of an array left open (`probetool a,`), or in the parameter part of `-Name:ab` or `-Name:`.
4. **The word** is what the engine passes for the element:
   - no element: the empty word;
   - a bare word: its value, with escapes and quotes removed (`sub`, `--opt=val`, ``a` b`` gives `a b`, `a"b c"d` gives `ab cd`);
   - a quoted string without a variable: its value between plain quotes of its kind, which also closes a quote left open (`'it''s'` gives `'it's'`, `"a b` gives `"a b"`, `'a b` gives `'a b'`);
   - a number or a parameter token: as typed (`5`, `-x`).
5. `$cursorPosition` is the offset in the whole line.
6. A native completer gets `($wordToComplete, $commandAst, $cursorPosition)`.
7. A parameter completer gets `($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)`, with the target's `CommandName` and `ParameterName`, which is what the engine passes for an alias, other casing, and an abbreviated parameter. `$fakeBoundParameters` holds each parameter the static binder (`StaticParameterBinder.BindCommand($commandAst, $true)`) binds whose argument evaluates without running code: a constant, `$true`, `$false`, `$null`, or an array of these, with that value; a bare switch as `$true`, and `-Switch:$true` or `-Switch:$false` as given. The engine also evaluates variables and arithmetic (`-Other $x` gave `xval`, `(1+1)` gave `2`); `Measure-Completer` leaves those parameters out, and its help says so. A line the static binder cannot bind (two parameters given no argument, or one positional argument given twice) gives an empty table, where the engine passes what it bound.

The line is refused before any target is measured when it cannot be completed, with the prefix `Failed to measure the completer. `:

- no command at the cursor: `The input text has no command at cursor position <n>.`
- the cursor on the command name: `The cursor at position <n> is on the command name '<name>'. Place it in an argument.`
- the cursor on a variable (`$x`), a splat (`@x`), a bare word with a variable (`a$x`), a parenthesised expression, a subexpression (`$(a)`), a hashtable (`@{a=1}`), a script block, a here-string, or a redirection target (`a > f`), where the engine calls no completer: `The cursor at position <n> is on '<text>', where PowerShell calls no argument completer.`
- the cursor on a quoted string with a variable or subexpression (`"a$x"`): `The cursor at position <n> is on the expandable string '<text>', which PowerShell evaluates before it calls the completer. Give the evaluated text instead.` The engine passed `"axval"`; evaluating the string would run code.

A target the line does not run is refused for that target only (section 2.6), before a Pending target is loaded. The line runs a native target when the command element is a word or quoted string whose value, file name, or file name without extension equals the target's `CommandName`, ignoring case (`probetool.exe`, `C:\x\probetool.exe`, `PROBETOOL`, and `probetool.cmd` ran the `probetool` completer); an alias of a native command does not (`pt` aliased to `probetool` did not). It runs a parameter target when the value equals the `CommandName`, ignoring case, or is an alias that resolves to it from the global scope; a module-qualified name (`Microsoft.PowerShell.Management\Get-ChildItem`) does not, although the engine completes it.

For a parameter target, three more lines are refused for that target only, each as the engine calls no completer there (appendix A, run 7):

- **A parameter name.** The element is a parameter token (`Invoke-TestTool -Name`, `-Na`, `--`) or a bare lone `-` that is an element of the command (`Invoke-TestTool -`): `The cursor at position <n> is on a parameter name, where PowerShell calls no argument completer.` The exception is `--` written as the argument of the target's own parameter, directly after it (`-Name --`) or attached to it (`-Name:--`): the engine calls the completer there with the word `--`, and so does `Measure-Completer`. `--` after another parameter (`-Other --`) stays refused.
- **A lone dash written as a string.** The element's value is exactly `-` but it is not a bare `-` element of the command: quoted (`"-"`, `'-'`), escaped (`` `- ``), or attached (`-Name:-`, `-Name:"-"`): `The cursor at position <n> is on '<text>', a lone dash, where PowerShell calls no argument completer.` A string of more than one dash (`"--"`, `---`) or with other characters (`"-x"`) is a word.
- **After the end of parameters.** The element comes after a `--` token of the command (`Invoke-TestTool -- -Name`, `-- a`, `-Name -- b`): `The cursor at position <n> is after '--', where PowerShell calls no argument completer.` With no element under the cursor (the empty word) the line is not refused: `-Name -- ` is completed by the engine with the empty word, and so is it here.

Lines the engine does not complete that are measured anyway, as the help says: a line with a binding error (`-Name a -Name b`); a cursor in another parameter's argument, or in its parameter part (`-Other x` or `-Flag:` for the `-Name` target); the empty word after a `--` that is not the target parameter's argument (`Invoke-TestTool -- `); for a native target, a word after `--` (`probetool -- -x`) and a static member (`probetool [int]::MaxValue`, where the engine completes the member); and, around a parse error at the cursor (a comma with nothing before it, a parenthesis left open), a line the engine does not complete can be measured and one it completes can be refused. Which parameter the cursor sits on is not checked; the default line puts it in the target's own argument.

### 2.3 The call

- The completer is the script block in the target's live runtime entry, read when the target is measured, never one carried on a piped record.
- **Error preference** (question 3). The completer runs with `$ErrorActionPreference` `Continue` whatever the caller's preference, local or global, so a non-terminating error stays non-terminating and goes on the record. This differs from the engine under a global `Stop`, which returns no matches from such a completer (`{ Write-Error 'x'; 'after' }` gave the directory's file names, run 6); the help says so. `-ErrorAction` on `Measure-Completer` applies to its own errors only.
- **Results.** The output is taken as one collection, not unrolled, as `Test-CompleterRegistration`'s observer takes it (line 233), and each item is counted once, an item that is itself a collection included. The counts follow PowerShell 7.7 on every engine; they do not imitate an older engine's failure (section 14).
  - `DiscardedCount` is the number of items PowerShell 7.7 discards: `$null`; when the output is a single item, an item whose base object is the empty string, whatever its text; an item that is not a `CompletionResult` and whose text (`PSObject.ToString()`) is empty, such as `''` or an empty array; and an item whose text cannot be taken because `ToString()` throws. PowerShell 7.7 and 7.4 to 7.6 alike throw on that last item and fail the completion (`TabExpansion2` throws; innermost exception the one `ToString()` raised), so it is never a match.
  - `ResultCount` is every other item: the number of items PowerShell 7.7 turns into matches (`'aa'`, a `CompletionResult`, `5`, `$null` give 3 and 1; `,@('n1', 'n2')` gives 1 and 0).
  - A `DiscardedCount` above 0 means the completer writes items PowerShell 7.7 ignores and 7.4 to 7.6 fail on: those engines throw for a `$null` item (`NullReferenceException`) and for an empty item (`ArgumentNullException`), so pressing Tab offers nothing from that completer. A single item whose base object is `''` but whose text is not empty is the one case 7.4 to 7.6 complete: they make a match of its text, which 7.7 discards; the counts follow 7.7.
  - On PowerShell 7.7, when every item is discarded, the prompt falls back as it does for a completer that writes nothing (for a native command, to file names), except when the output is a single `$null` or a single item whose base object is `''`, which 7.7 takes as completed with no results (appendix A, run 7).
  - Counting adds no warning, no error, and nothing to `ErrorCount` or `Error`.
- **A terminating error** ends the call: `Error` holds the message of its innermost exception, or, for an error a `Stop` preference made terminating (`Write-Error 'x' -ErrorAction Stop`), the message of the error it stopped on, without PowerShell's "The running command stopped because ..." wrapper. `ResultCount` and `DiscardedCount` are 0, as the completer contributed no match (at the prompt a native command then falls back to file names). A `break` or `continue` that leaves the completer ends the call the same way, with no output and an empty `Error`.
- **Non-terminating errors** are not written to the caller's error stream. `ErrorCount` counts them, and `-Verbose` writes each as `'<RuntimeKey>' wrote an error: <message>`.
- **`$Error`.** The errors the completer raises, and those raised while an item's text is taken, are added to `$Error`, and `Measure-Completer` leaves them there (a completer that throws adds two entries, where `TabExpansion2` adds one). The caller's error stream and `-ErrorVariable` get none of them.
- Host, warning, information, and verbose output from the completer reach their streams, as at the prompt.
- **Timing.** `ElapsedMilliseconds`, a `double` from a high-resolution `Stopwatch`, runs from the start of the call to the end of its output. Each target is called once, compilation included (a trivial completer: about 19 ms first, 0.12 ms after, research run), as the first tab press pays it.
- A completer that blocks, for example on `Read-Host`, blocks the command as it blocks the prompt, and Ctrl+C stops both (not verified interactively).

### 2.4 States

The state is read just before each target is measured, as `Get-Completer` would report it.

| State | What happens | Record |
| --- | --- | --- |
| Active | called | `State` Active |
| Discovered | called | `State` Discovered |
| Stale or Failed, with a live runtime entry from outside the module | the live entry is called, as the prompt runs it (question 21) | `State` Conflicted |
| Stale, no runtime entry | nothing called | `State` Stale, `Error` `The managed registration is stale and nothing is registered in the runtime, so there is no completer to call.` |
| Failed, no runtime entry | nothing called or loaded | `State` Failed, `Error` the record's `LoadError`, which stays unchanged |
| Pending | loaded, then called | `State` Pending, with `LoadMilliseconds` |

A Failed record with a foreign runtime entry is returned by `Get-Completer` with a Conflicted twin, as a Stale one is (`src/Public/Get-Completer.ps1` line 211; run 6), so the two rows agree.

PowerShell's native fallback completer (7.6 and later) is listed by `Get-Completer` as a Discovered native record with the key `___ps::<native_fallback_key>@@___` (seen on 7.7.0). It is refused for that target: `The target is PowerShell's native fallback completer, which Measure-Completer does not measure.`

**Pending.** Measuring a Pending target loads it as the first tab press would (`src/Private/Invoke-CompleterLazyStub.ps1`): the script is imported under the record's tier, and the target and every Pending sibling of the same script and tier become Active (research run).

- `LoadMilliseconds` runs from the start of the load until the load ends; it excludes the call.
- When the target is then Active, it is called as in section 2.3, and `ElapsedMilliseconds` is that call alone.
- When the load fails, the target becomes Failed with its `LoadError`, as at the prompt, and nothing is called: `State` Pending, `LoadMilliseconds`, `Error` the new `LoadError`, no `ElapsedMilliseconds` or `ResultCount`.
- When the load ends with the target neither Active from this load nor Failed (a trusted script that registered or removed its own target, which the stub leaves as it is, lines 166 to 181), nothing is called: `Error` `The load did not activate the target; it is now <state>.`, where `<state>` is the managed record's state, `Discovered` when only a runtime entry is left, or `unregistered` when nothing is.
- A sibling measured later in the same call is Active by then and reported so.

### 2.5 The record

`CompleterActions.CompleterMeasurement`, sealed, in the `CompleterActions` namespace, built as the other public types are (strings default to empty and store empty for `$null`). Properties, in order:

| Property | Type | Value |
| --- | --- | --- |
| `Key`, `RuntimeKey`, `CommandName`, `ParameterName` | string | the target's; `ParameterName` empty for a native target |
| `IsNative` | bool | |
| `CompleterType` | `CompleterActions.CompleterType` | |
| `State` | `CompleterActions.CompleterState` | before the call (section 2.4) |
| `InputText` | string | the line used, given or default |
| `CursorPosition` | int | |
| `WordToComplete` | string | the word passed |
| `LoadMilliseconds` | `double?` | Pending only |
| `ElapsedMilliseconds` | `double?` | `$null` when not called |
| `ResultCount` | `int?` | section 2.3; `$null` when not called |
| `DiscardedCount` | `int?` | section 2.3; `$null` exactly when `ResultCount` is |
| `ErrorCount` | int | non-terminating errors written; 0 when not called |
| `Error` | string | the terminating error, the load error, or the not-called reason |

The matches are not on the record (question 17); `Test-CompleterRegistration -TargetOnly` shows them. The format file gains a table view with the columns `Command`, `Parameter`, `State`, `Load (ms)`, `Elapsed (ms)`, `Results`, `Discarded`, and `Error`; times show two decimal places in the current culture (`12.35` under en-US, `12,35` under de-DE), and a `$null` value is blank. `[OutputType('CompleterActions.CompleterMeasurement')]`. Each record is written as soon as its target is measured, before the next target is called.

### 2.6 Errors per target

Non-terminating errors, one per target, in `Reset-Completer`'s style (`Reset-Completer.ps1` lines 120 to 136): ID `CompleterMeasureFailed`, category `InvalidOperation`, target object the runtime key, prefix `Failed to measure the completer '<RuntimeKey>'. `:

- no registration (question 22): `No completer registration was found for the requested target.` (`Reset-Completer`'s text);
- a line that does not run the target: `The input text runs '<name>', not '<CommandName>'.`;
- the parameter-target and native-fallback refusals of sections 2.2 and 2.4.

An input object that does not resolve gives one on the error stream with `Failed to measure the completer. ` and the resolver's message, target object the input object, as `Reset-Completer.ps1` line 153 writes it; as for `Reset-Completer`, `-ErrorVariable` also collects the shared resolver's inner errors. A `-CommandName` that selects nothing in the `Command` set gives one, target object the name: `Failed to measure the completer. No completer registration was found for the command '<name>'.` Whatever a completer does goes on its record, never in these errors. Verbose, per target: `Measured '<RuntimeKey>': <State>, load <n> ms, call <n> ms, <n> results.`, leaving out the parts that do not apply.

No `SupportsShouldProcess` (question 20). The help says measuring a Pending target loads it, as `Test-CompleterRegistration`'s help does.

## 3. Register-Completer -FromGenerator

```text
Register-Completer -CommandName <string[]> -FromGenerator <string> [-Force] [-PassThru] [-WhatIf] [-Confirm]
```

A new set, `Generator`. `-CommandName` is mandatory there and not bound from the pipeline (question 5). `-FromGenerator` is a `[string]`; an empty string binds and is refused by section 3.1's rule. None of `-Native`, `-ParameterName`, `-ScriptBlock`, `-Path`, `-LiteralPath`, `-Lazy`, `-Trusted`, or `-InputObject` combines with it. `CommandParameter` stays the default.

The command splits the string (3.1), resolves the program (3.2), asks `ShouldProcess` (3.8), runs it (3.2), checks the printed text (3.3), runs the text in a capture scope (3.4), selects the targets (3.5), and registers all of them or none (3.7). Every failure is terminating and prefixed `Failed to register completers from the generator '<FromGenerator>'. `. On a failure the module itself writes no registration; what the generated text did while it ran is section 3.7's and 3.10's subject. The one way out of the command that is neither a result nor an error is a labeled `break` or `continue` in text the generated script runs through `Invoke-Expression`, which section 3.3 cannot see (section 3.10).

`'<path> <arguments>'` in the messages below is the resolved program path and the arguments, joined with single spaces as given, unquoted, as the help probe's messages show them.

### 3.1 The generator string

The string is parsed as PowerShell and must be one command of literal elements (appendix A, run 5):

| String | Program / arguments |
| --- | --- |
| `rustup completions powershell` | `rustup` / `completions`, `powershell` |
| `gh completion -s powershell` | `gh` / `completion`, `-s`, `powershell` |
| `tool --shell=pwsh` | `tool` / `--shell=pwsh` |
| `tool "a b" 'c d'` | `tool` / `a b`, `c d` |
| `tool --flag="a b"` | `tool` / `--flag=a b` |
| `tool 5 1kb` | `tool` / `5`, `1kb` |
| `& "C:\Program Files\PowerShell\7\pwsh.exe" -NoProfile -File 'C:\a b\gen.ps1'` | the path / `-NoProfile`, `-File`, `C:\a b\gen.ps1` |

- An element is a bare word or quoted string with no variable or subexpression, which passes its value; a number, which passes its text; or a parameter token without an attached argument, which passes its text. The first element is the program.
- A leading `&` is allowed, because a quoted program path is otherwise a parse error (`"C:\Program Files\x.exe" completion`).
- Arguments are passed literally: `~` and wildcards are not expanded, and a relative path in an argument resolves against the program's working directory, the temporary directory (section 3.2), not the caller's.
- Anything else is refused with `The generator must be one program followed by literal arguments, such as 'rustup completions powershell'. ` and the reason, naming the text: `The string is empty.`; `'<g>' does not parse: <message>`; `'<g>' holds more than one statement.`; `'<g>' is not a command.` (no statement, an assignment, a pipeline chain, a quoted string alone, a `using`, `param`, `trap`, or named block); `'<g>' is a pipeline.`; `'<g>' ends with &, which would run it as a background job.`; `'<g>' uses the dot operator.`; `'<redirection>' is a redirection.`; `'--%' is the stop-parsing token.`; `'<element>' is a variable.`, `... a subexpression.`, `... an expandable string.`, `... an array.`, `... a parameter with an attached argument.`, or `... is not a literal.`; `The program name in '<g>' is empty.`
- Arguments go through `ProcessStartInfo.ArgumentList`, one each, with no shell.

### 3.2 Running the generator

As the help probe resolves and runs a program:

- **Resolution** (`src/Private/Resolve-CompleterHelpProbeApplication.ps1`): the first application `Get-Command -CommandType Application` returns, matched literally, so no function, alias, or script of that name runs; on Windows only a console `.exe`, or an app execution alias whose target is one; elsewhere any application. A full path resolves too (run 5).
- **Running** (`src/Private/Invoke-CompleterHelpProcess.ps1`): no shell or window, standard input closed at once, the temporary directory as working directory, `NO_COLOR=1`, both streams read, each up to 1 MiB, and one 5-second deadline, the help probe's (`src/Bootstrap.ps1` line 6; question 16). Generators measured 13 to 182 ms, the typer one 859 ms.
- **Decoding** as `src/Private/ConvertFrom-CompleterHelpOutput.ps1` decodes, a byte-order mark and UTF-16 output included; every generator surveyed printed UTF-8 without a mark.

Unlike the probe, which ignores the exit code and uses whatever text came back, a generator fails on:

| Outcome | Error |
| --- | --- |
| Nothing resolves | `The program '<name>' was not found as an application.` |
| Resolved but may not run | `'<path>' was not run: <reason>.`, the resolver's reason alone, without the help probe's advice to pass `-HelpText` |
| It cannot be started | `'<path>' could not be started: <message>` |
| Running at the deadline | `'<path> <arguments>' did not exit within 5 seconds and was stopped.` |
| A descendant holds the output | `'<path> <arguments>' exited but left a process holding its output.` |
| A non-zero exit | `'<path> <arguments>' exited with code <n>.` |
| Standard output over 1048576 bytes | `'<path> <arguments>' wrote more than 1048576 bytes to standard output, the limit for a generator.` |
| Standard output blank | `'<path> <arguments>' wrote no script to standard output.` |

- Why: `rustup completions` exits 1 with 4,445 bytes of help on standard output, and `cargo-binstall completions powershell` exits 76 with an error line that parses as PowerShell; `bun completions` exits 0 with nothing on standard output; `uv` prints 761,898 bytes, 73 percent of the cap. Output over the cap is never cut; exactly 1048576 bytes is within it.
- Standard error is never the script. When the run fails on the exit code or blank output and standard error is not blank, the message gains ` It wrote: ` and its first three non-blank lines, each trimmed, joined with ` / `, and cut to 500 characters, or to 499 when the 500th would split a surrogate pair. When the run succeeds with standard error not blank, one warning gives the same excerpt, `'<path> <arguments>' wrote to standard error: <lines>`, and registration goes on. No generator surveyed wrote to it on success.
- Verbose: the probe's `Resolved '<name>' to the application '<path>'.`, then `Ran '<path> <arguments>': exit <n>, <n> bytes, <n> ms.`

### 3.3 Checking the printed text

Before any of it runs, the text is parsed and refused (question 10) when it:

1. has parse errors: `The output of the generator is not a PowerShell script: <n> parse errors, the first at line <l>, column <c>: <message>` (`gh completion -s bash` gives 189);
2. defines a function or filter named `TabExpansion` or `TabExpansion2`, scope-qualified or not: `The output of the generator defines the function '<name>', which would replace PowerShell's completion entry point.` (`pip completion --powershell` does);
3. defines a function or filter with `global:`: `The output of the generator defines the global function '<name>'.`;
4. calls neither `Register-ArgumentCompleter` nor `Invoke-Expression` (or `iex`), by those unqualified names: `The output of the generator calls neither Register-ArgumentCompleter nor Invoke-Expression, so it registers no completer.` This stops non-PowerShell text that parses from running;
5. holds a `break` or `continue` with a label that no loop or `switch` enclosing it in the text defines, or with a label that is not a literal name (`break $label`): `The output of the generator contains '<statement>', whose label no enclosing loop in the text defines, so it would end a loop outside the script.` Such a statement would leave the capture, or the completer at a later tab press, and end or skip a loop of the caller without an error (2026-12-07, section 14). `:outer foreach ($x in 1, 2) { break outer }` passes.

The checks run in this order and stop at the first refusal. Definitions and calls are found anywhere in the text, nested ones included, and a class's methods are not functions. In items 2 and 3, `<name>` is the function's name without its scope qualifier (`function script:TabExpansion2` gives `TabExpansion2`). Item 1 reads `1 parse errors` for one error.

An unlabeled `break` or `continue` outside any loop of the text, or `exit`, ends the text where it stands, as if it had reached its end: what it registered before is registered, and the call goes on.

`Invoke-Expression` is admitted (question 11) because `just` prints a three-line script that runs `just` again and pipes the real script to it. The checks see only the text the generator printed: text that a generated script passes to `Invoke-Expression` is not checked, capped, or bounded, item 5 included (section 3.10).

The strict grammar is never applied (decision 5). Of 13 outputs run through it (appendix A, run 3's registering ones except `uvx`, plus `pip`), 7 pass (the clap scripts) and 6 do not (`gh`, `kubectl`, `docker`, `aimem`, `just`, `pip`).

### 3.4 Capture

The text runs once, as one script block so `using namespace` covers all of it, dot-sourced in a new capture module. While it runs, `$ErrorActionPreference` in the capture module is `Stop` and read-only, so the text cannot turn the preference off and hide its errors: an assignment to it at the text's top level, even to `Stop`, fails the call with `The script the generator printed failed: Cannot overwrite variable ErrorActionPreference because it is read-only or constant.` (2026-12-07). Any error, terminating or not, fails the call (question 12): `The script the generator printed failed: <message>`, where `<message>` is the error the text met, without PowerShell's "The running command stopped because ..." wrapper. The capture module is not imported anywhere, as for `Import-CompleterScript` today (`src/Private/Import-CompleterScriptDefinition.ps1` lines 50 and 98), so the functions and variables the text defines in the ordinary way stay in it.

**The recorder.** In the capture module `Register-ArgumentCompleter` is a function that records each call. It declares the real cmdlet's three sets on every engine, with `-ParameterName` as `[string[]]`, wider than the cmdlet's `[string]`, so a trusted script that passes an array keeps importing one record per name (`tests/CompleterImporter.Tests.ps1` line 548):

```text
Register-ArgumentCompleter -CommandName <string[]> -ScriptBlock <scriptblock> [-Native]
Register-ArgumentCompleter -ParameterName <string[]> -ScriptBlock <scriptblock> [-CommandName <string[]>]
Register-ArgumentCompleter -ScriptBlock <scriptblock> [-NativeFallback]
```

- The first form records a native registration per name, with or without `-Native`; the engine stores the cobra form, `-CommandName 'gh' -ScriptBlock ${__ghCompleterBlock}`, as native (research run).
- The second form records parameter registrations, and without `-CommandName` an every-command one; the third records a native fallback. `-FromGenerator` registers none of these (section 3.5).
- The block, inline or in a variable, is rebound to the capture module, where it finds the text's functions and script variables at each tab press; the cobra completers call two such helpers.
- `Invoke-Expression` in the text runs in the capture module and reaches the recorder, so `just`'s second stage is captured. That second `just` runs in the caller's current directory.

**Neutralised commands** (question 9). In the capture module these do nothing while the text runs, and each one called gives one warning per invocation of `Register-Completer`:

| Command | Why |
| --- | --- |
| `Set-PSReadLineKeyHandler`, `Remove-PSReadLineKeyHandler`, `Set-PSReadLineOption` | PSReadLine neutrality; the typer script binds Tab to `MenuComplete` |
| `Import-Module` | it can reach outside the capture scope (`-Global`); the typer script uses it only for PSReadLine, and a module a completer needs at tab time autoloads |
| `Set-Alias`, `New-Alias` with `-Scope Global` | a global alias can shadow any command. With no scope, `Local`, or `Script` they create the alias in the capture module, where the completer finds it; with `Private`, in the text's top-level scope, where the text sees it and the completer at tab time does not, as the cmdlet behaves at that level; a numeric scope counts from where the text stands, as it would for the cmdlet, so `-Scope 1` from the text's top level is the global scope (section 3.10) |

Warning, one per distinct command, in the order first called, also when the text then fails: `The script the generator '<FromGenerator>' printed called <Command>, which CompleterActions did not run: a generated script may not change PSReadLine, import modules, or define global aliases.`

**After the text runs,** before the call returns, the `Stop` preference, the recorder, the neutralising functions, and the capture's own state are removed from the capture module. What remains there is what the text defined, a function it defined under one of those names included. At each tab press the captured completer therefore runs under the session's preference, and a command it calls, `Set-PSReadLineOption` or `Register-ArgumentCompleter` included, is the real one, as for the same script pasted into the session. Shown in run 6: a captured completer that writes a non-terminating error and then a match returned the match.

On the saved outputs (appendix A, run 3) these rules captured one native target from each of the 13 that register, with the same matches as the pasted script for cobra, the key handlers unchanged for typer, and no global function or alias added, in 18 to 66 ms.

Nothing captured: `The script the generator printed registered no completer.`

### 3.5 Targets

`-CommandName` names the native targets to register; the script's other registrations are not registered. A name given twice is registered once, and each record carries the name as `-CommandName` gives it, as the other forms do. When the script registers the same native name more than once, the last block is used, as the engine keeps the last registration.

- A name the script does not register natively fails the call: `The script the generator printed does not register a native completer for '<name>'. It registers: <list>.`, listing native keys as `'<key>'`, then others as `'<command>' / '<parameter>' (parameter)`, `'<parameter>' (every command)`, or `(native fallback)`. This mirrors the lazy form (`src/Public/Register-Completer.ps1` lines 335 to 342).
- Each registration not named gives the verbose line `The generator '<FromGenerator>' also registers <item>, which -CommandName does not name, so it was not registered.`
- No `.exe` twin is added. On 7.7.0 a completer for `rustup` also answers `rustup.exe` and a full path, while one for `x.exe` does not answer `x`. So `-CommandName gh, gh.exe` fails for a generator that registers `gh`; the help says so.

Every generator surveyed registers one bare name equal to the tool's, natively, and nothing else.

### 3.6 The record

| Property | Value |
| --- | --- |
| `Source`, `IsManaged`, `State` | `Managed`, `$true`, Active |
| `Trusted` | `$true` (decision 5) |
| `ScriptPath` | empty |
| `ImportModule` | the capture module, set directly; today `ImportModule` comes only from the table of imported blocks, which is keyed on a script path a generator record does not have |
| `ScriptBlock`, `ScriptText` | the captured block, bound to the capture module, and its text |
| `Generator` | the `-FromGenerator` string as given |

`Generator` is empty on every other record (question 1). Every record the module writes for the target keeps it: the stored record, emitted copies, and the Stale record `Get-Completer` rebuilds when the entry changed outside the module (`Get-Completer.ps1` line 208). `ImportedCompleterRegistration` does not gain it.

### 3.7 All or none, the same generator again, and -Force

**All or none** (question 8). Every selected target is checked against the current state with the module's replacement rules before anything is written; any problem fails the call with the first problem's existing text (`A module-managed completer registration already exists for '<key>'. Use -Force to replace it.` or the runtime one, `src/Private/Resolve-CompleterRegistrationConflict.ps1` lines 197 and 203). The targets are then written as one batch, and a failed write restores every target of the call, as `Import-CompleterSet` writes a set (`src/Private/Add-CompleterRegistration.ps1`). Today `Register-Completer` writes one target at a time (`Register-Completer.ps1` lines 394 to 415), so a two-name call can leave the first registered when the second fails (research run). This changes for `-FromGenerator` only.

**A failed capture is not undone,** with one exception (question 14): when the capture fails, because the text failed, registered no completer, or was left by a labeled `break` or `continue` (section 3.10), the process environment variables the text set or removed are put back as they were before it ran. A call that fails later, at target selection, a conflict, or the write, does not restore them. `just`'s first stage sets `JUST_COMPLETE` and removes it on its last line; if the second stage fails, a leftover value would make every later `just` in the session print its completion script. Anything else the text did stays (section 3.10).

**The same generator again** (question 13). A target whose live managed record carries the same `Generator` and a block with the same text, both compared ordinally, is left as it is, and `-PassThru` returns it; the generator still runs, since its output is what is compared. A profile dot-sourced twice does not fail. This is a new rule: today a same-text block from another module needs `-Force` unless both are imported records of one script or share a module (`Resolve-CompleterRegistrationConflict.ps1` lines 181 to 192), and each capture is a new module. A change in a helper alone is not seen; `-Force` registers it.

**Anything else** over an existing registration needs `-Force`, with the existing texts: changed text (an upgraded tool), another generator string, a record that is not a generator's, a Stale record, or an unmanaged entry such as the one a pasted profile line made. `-Force` replaces every selected target.

### 3.8 -WhatIf and -Confirm

- The split and the resolution happen before `ShouldProcess`, so their failures show under `-WhatIf` too, as the grammar check does for lazy registration. Nothing runs before it.
- One `ShouldProcess` call, however many names, target `<CommandName>` (names joined with `, `), action `Register completers from the output of '<path> <arguments>'`. Under `-WhatIf` the generator does not run; the help says the targets it would register are unknown until it runs. Declining `-Confirm` runs nothing and registers nothing.
- `ConfirmImpact` stays `Medium`. No further confirmation per target.

### 3.9 Output and messages

`-PassThru` writes each selected target's record in `-CommandName` order. Verbose, after section 3.2's lines: `Captured <n> registrations from the output of '<FromGenerator>': <keys>.`, where `<keys>` lists the registrations in section 3.5's item format and order and `<n>` counts one per name and per command and parameter pair; the not-named lines; then per target `Registered '<key>' from the generator '<FromGenerator>'.` or `'<key>' is already registered from the generator '<FromGenerator>'.`

### 3.10 Trust

The help and `about_Import_Completers` say this plainly:

- **The generated text is trusted code.** `-FromGenerator` runs a program you name, once, then runs the PowerShell it printed with your session's full rights, before any record exists. It is the trust of the usual profile line `<tool> completion powershell | Out-String | Invoke-Expression`. As for that line, the execution policy does not apply to the text, which runs as a script block and is never a file. The strict grammar is never applied (decision 5).
- **The checks are guard rails against accidents, not a sandbox.** The checks of section 3.3 catch the wrong shell's output, non-PowerShell text, and the known ways a completion script replaces PowerShell's entry points. The neutralised commands of section 3.4 catch the known session-altering commands when they are called by their plain names. Neither stops code that means to get past them.
- **Known limits.** Each of these gets past the guard rails (appendix A, run 6, and the review's probes):
  - a module-qualified call, such as `PSReadLine\Set-PSReadLineOption`, or `Microsoft.PowerShell.Core\Register-ArgumentCompleter`, which writes the live completer table during capture and leaves the entry there even when the call then fails;
  - a call through `& (Get-Command ... -CommandType Cmdlet)`, a .NET call such as `[Microsoft.PowerShell.PSConsoleReadLine]::SetKeyHandler`, or the function and variable drives (`Set-Item Function:global:x`);
  - a `$global:` assignment, `Set-Variable -Scope Global`, and `Set-Alias` or `New-Alias` with a numeric scope (`-Scope 1` from the text's top level is the global scope);
  - any text the generated script runs through `Invoke-Expression`, which skips every check of section 3.3, and any program it starts, which is found by ordinary command lookup and runs without the cap, the deadline, or closed standard input (`just`'s second stage is such text); a labeled `break` or `continue` in that text that names a loop of the caller leaves `Register-Completer` with no error and no output and registers nothing (`break` ends the caller's loop, `continue` skips the rest of its pass);
  - a full program path that holds `[`, `]`, or a backtick, which the shared resolver reports as not found, as the help probe does; and a NUL character in an argument, which the program receives cut at the NUL, without an error;
  - files, the registry, the network, processes, and environment variables (apart from the restore of section 3.7);
  - whatever the completer does at each tab press later: the cobra completers run the tool through `Invoke-Expression` on every press, and `just`'s embeds the absolute path of `just.exe`.
- Constrained language mode is not verified: what the text and the capture do in a constrained session was not run.

## 4. Generator records in the other commands

| Command | On a generator record |
| --- | --- |
| `Get-Completer` | returned like any managed record, with `Generator` |
| `Unregister-Completer` | removes it like any managed record |
| `Test-CompleterRegistration` | tests it (research run: `rustup to` gives `toolchain`) |
| `Measure-Completer` | measures it as Active |
| `Register-Completer`, other sets with `-Force` | replace it like any managed record; the new record's `Generator` is empty |
| `Register-Completer -InputObject`, given a generator record | over its own live record without `-Force`, a no-op that keeps the record, as for any same block; otherwise builds a record from its script block with `Generator` empty and `Trusted` `$false`. 3.1.0 carries a piped record's `Trusted` (`Resolve-CompleterInputObject.ps1` lines 193 to 197), so the module drops it for a piped `CompleterRegistration` with a non-empty `Generator` only; every other input keeps its 3.1.0 behaviour |
| `Reset-Completer` | refuses it (question 6) |
| `Export-CompleterSet` | leaves it out (question 7) |

**Reset-Completer.** With no `ScriptPath`, a generator record meets the script-block text today (`Reset-Completer.ps1` line 225). After 3.2.0 the reason is `The completer registration '<key>' was registered from the generator '<Generator>', so there is no script to reload. Run Register-Completer -CommandName <names> -FromGenerator '<Generator>' -Force to run the generator again.`, in the same non-terminating `CompleterResetFailed` error. `<names>` is every managed target whose `Generator` equals this one, joined with `, `, unquoted, so a name that needs quoting does not run as printed. In the `-FromGenerator` argument only, each single quote of the generator, typographic ones included, is doubled, so the line runs as written for the `&` form too; the first `'<Generator>'` shows it as given. A Stale generator record gets this text too, not the generic stale text; a Stale or Failed record whose runtime entry was replaced outside the module still gets the existing `-AllowUnmanaged` text first.

**Export-CompleterSet.** Without input it selects only records with a `ScriptPath` (`src/Public/Export-CompleterSet.ps1` line 189), so a generator record is already out; after 3.2.0 each gives a warning, `The completer '<key>' was registered from the generator '<Generator>' and has no script file, so it is not in the set.` Script-block records stay silently out. A piped generator record fails as a script-block record does today (line 246), with `The completer '<key>' was registered from the generator '<Generator>'. A completer set holds script files; save the generator's output to a file and register that file to put it in a set.`

## 5. The trusted capture's recorder

`Import-CompleterScript` captures with a `Register-ArgumentCompleter` whose sets require `-Native` or `-ParameterName` (`Import-CompleterScriptDefinition.ps1` lines 58 to 78), so the cobra form fails under `-Trusted` with `Cannot process command because of one or more missing mandatory parameters: ParameterName.`, surfaced as `The expression after '&' in a pipeline element produced an object that was not valid` (research run, reproduced by the review), although the same script works pasted at the prompt.

After 3.2.0 the trusted import uses section 3.4's recorder (question 4), on every engine:

- the form without `-Native` imports one native record per name;
- `-ParameterName` without `-CommandName` fails: `Failed to execute completer script '<path>' in the import scope. The script registers a completer for the parameter '<name>' of every command, which CompleterActions does not manage. Name the command with -CommandName.`;
- `-NativeFallback` fails: `... The script registers a native fallback completer, which CompleterActions does not manage.`, whether or not the running engine's cmdlet has that parameter;
- every form 3.1.0 accepts gives the same records.

The neutralised commands, the `Stop` preference, and the clean-up of section 3.4 apply to `-FromGenerator` only: a trusted script is its author's, and the import keeps its 3.1.0 behaviour otherwise. The strict tier is unchanged.

## 6. Documentation

- **Command help** (`src/docs/CompleterActions/*.md` and the MAML, plus the comment help in `src/Public/*.ps1`, which a test reads):
  - new `Measure-Completer.md`: the sets, section 2.2's rules and its differences from the engine, the error-preference difference, the states, the Pending load, and three examples (`-CommandName git | Sort-Object ElapsedMilliseconds -Descending`, `Get-Completer -State Pending | Measure-Completer`, and `-InputText` with `-CursorPosition` on a parameter target, showing that the word is whatever the cursor sits on);
  - `Register-Completer.md`: the `Generator` syntax block, `-FromGenerator`, the set added to `-CommandName`, `-Force`, and `-PassThru`, the `.cmd` non-goal, section 3.10, and examples for `rustup` and `gh`;
  - `Reset-Completer.md`, `Export-CompleterSet.md`: section 4's sentences; `Get-Completer.md`: `Generator`; `Import-CompleterScript.md`: section 5; `CompleterActions.md`: the thirteenth command.
  - The 2026-12-07 rulings reach the help as well: in `Measure-Completer`'s page, comment help, and about section, the two counts as section 2.3 states them (the item whose text cannot be taken, the single `''` item, and the 7.7 fallback), the `$Error` sentence, and the three dash rules of section 2.2; in `Register-Completer`'s `-FromGenerator` help and about step 6, the read-only preference, item 5 of section 3.3, and what an unlabeled `break`, `continue`, or `exit` does.
- **`about_Import_Completers`**: `REGISTERING A TOOL'S OWN COMPLETION SCRIPT` after `CHOOSING A TIER`, with section 3 in short and 3.10 in full; `MEASURING A COMPLETER WITH MEASURE-COMPLETER` after `VERIFYING REGISTRATIONS WITH TEST-COMPLETERREGISTRATION`, saying when to use which; the cobra form in `THE TRUSTED TIER`.
- **`about_Completer_Sets`**: `THE PSREADLINE NEUTRALITY PROMISE` (lines 393 to 401) gains a sentence for each feature, the second saying that the promise covers the module's own code and that section 3.10's limits apply to a generated script; and the topic says generator records are not exported.
- **`README.md`**: the command table and the `src\Public` list. **`CHANGELOG.md`**: Added for the two features and `Generator`; Changed for section 1's two trusted-tier changes and section 4's messages. **`.github/copilot-instructions.md`** lines 6 and 8: thirteen commands, with `Measure-Completer` listed.
- `about_CompleterActions_Migration` is not touched; its counts are 3.0 history.

## 7. Performance: no regression

Neither feature adds work to an import, a set import, or a tab press that does not use it. The check is milestone 1's (`milestone-1-spec.md` section 10) with tag v3.1.0, extracted with `git archive` into a folder named `CompleterActions` and compiled with `Invoke-Build -Task compile`, as the baseline:

```powershell
.\tools\Measure-CompleterStartup.ps1 -CompleterRoot <scratch>\PS_Completers -BaselineModulePath <scratch>\v3.1.0\CompleterActions\build\CompleterActions -Iterations 10
```

The gate is `LazyNoHash`'s `RatioToBaseline` at 1.05 or lower; a run above it is repeated up to four runs, and a median above 1.05 is a regression to fix before merging. Reported, not gated: `Register-Completer -FromGenerator` for `rustup` and for `uv` (the largest output, parsed in 122.8 ms in the research run), and `Measure-Completer`'s `ElapsedMilliseconds` for a no-op completer on a second call, which bounds the command's own overhead inside the timed span (a bare direct call took 0.01 to 0.02 ms in run 6).

## 8. Linux and the older engines

The CI runs Windows and Ubuntu on 7.4, 7.5, 7.6, and preview. All eight legs are green on the implementing branch, on pwsh 7.4.22, 7.5.13, 7.6.10, and 7.7.0-rc.1, so the Pester checks of section 12 hold on each, in particular check 4, which compares section 2.2's derivation with `TabExpansion2` on each engine, and the capture checks, whose generators are `pwsh` scripts run by the suite's own `pwsh` in the `&` form. The runners' `pwsh` path holds no space (`D:\a\_temp\pwsh` on Windows), so a dedicated test runs `pwsh` through a link named `p s` to cover a program path with a space. The Windows-only resolution rules keep their existing platform split. Proven there, among the items this section listed as unverified: the cobra form without `-Native` is stored as native (check 22), the recorder's `-NativeFallback` handling and the fallback key (checks 7 and 22), the engine's `$fakeBoundParameters` and error-preference behaviour (checks 5 and 9), a bare-name completer answering `name.exe`, a full path, and other casing (check 4), and the counting rules of section 2.3 against 7.4 to 7.6 (check 10).

Still not proven, each a run only the owner can make:

| Item | Proven by |
| --- | --- |
| A measured completer calling `Read-Host` in an interactive host, and Ctrl+C | a manual run |
| Constrained language mode | a manual run in a constrained session |
| Real generators on Linux | the owner's WSL, where tools are installed |
| 7.4 to 7.6 on a local machine; 7.7.0 itself, which CI ran only as 7.7.0-rc.1 (the owner ran 7.7.0 on Windows) | a locally installed pwsh of each version |
| `npm completion`, `pnpm completion pwsh` | not run; both resolve to `.cmd` shims on Windows, which the first cut refuses |
| `Stopwatch` resolution on Linux | not checked; check 11 holds on the Ubuntu legs, which does not show the resolution |

## 9. Release

Per decision 2: the branch keeps `ModuleVersion = '3.1.0'` until the preview release commit, which stamps `3.2.0` and `Prerelease = 'preview1'`, tag `v3.2.0-preview1`. It soaks in the owner's profile and on the PS_Completers CI, which installs with `-Prerelease`. Stable `v3.2.0` is cut from the same code after a soak without a defect; a defect means `preview2`.

`AssemblyVersion` stays 3.0.0.0 (`src/Core/CompleterActions.Core.csproj` line 10), as decided for every 3.x release (`docs/roadmap-3.0/milestone-3-spec.md` line 84). The added type and property are additions, which keep every binding compiled against 3.0.0.0 working; the file and informational versions carry 3.2.0, as the `compile` task sets them. The pinned test `loads CompleterActions.Core 3.0.0.0 ...` (`tests/CompleterClasses.Tests.ps1` line 149) is unchanged.

**The surface after 3.2.0** is 13 functions, no alias. These pinned places change:

1. `CompleterActions.psd1` `FunctionsToExport` (lines 75 to 88): `Measure-Completer` after `Import-CompleterSet`.
2. `tests/CompleterActions.Tests.ps1`: "exports exactly the twelve functions and no alias" (line 1812, count at 1833); "resolves Get-Help with examples for all twelve commands from the build" (line 378, count at 388); a 3.2.0 twin of "resolves help for each parameter 3.1.0 adds"; "binds every piped object to the InputObject set of \<Command\>" (line 922) and the bare-key cases gain `Measure-Completer`.
3. `tests/CompleterClasses.Tests.ps1`: `CompleterRegistration`'s property list (lines 16 to 20) gains `Generator` last; a `CompleterMeasurement` case is added; "declares the 2.2.0 output type name on \<Command\>" (lines 132 to 146) gains `Measure-Completer`. The registration view's pinned header (line 125) is unchanged.
4. `CompleterActions.Format.ps1xml` gains the measurement view; the registration view keeps its seven columns.
5. `README.md`, `src/docs/CompleterActions/CompleterActions.md` and the MAML, `.github/copilot-instructions.md`, `CHANGELOG.md` (section 6), and `docs/roadmap-4.0.md` (section 10).

## 10. Proposed roadmap edits

The owner's edits to `docs/roadmap-4.0.md`. The owner accepted them on 2026-12-06 (question 23), and they are made in the commit that accepts this spec.

1. **Status line, milestone table, and the milestone 2 trigger paragraph:** milestone 2 started on 2026-12-05, its trigger waived by the owner starting it.
2. **The `Measure-Completer` item:** it calls the completer directly because the engine swallows a completer's exception, cannot attribute a match to one target or time one, and cannot separate a lazy load from the call; it adds a `-CommandName`-only target set, which the exit criterion needs; measuring a Pending target loads it and its siblings.
3. **The `-FromGenerator` item:** `-CommandName` is required; the output is trusted code, run once in a capture scope with guard rails, not a sandbox; all named targets or none; the generator is recorded in a new `Generator` property; a tool that resolves to a `.cmd` shim on Windows is out of the first cut.
4. **Exit criteria:** both hold as written. Add one for the shape a static reading would break: `Register-Completer -CommandName gh -FromGenerator 'gh completion -s powershell'; Test-CompleterRegistration -CommandName gh -Native -InputText 'gh pr ' -TargetOnly   # subcommands from gh, not file names`.
5. **Decision 5's reason:** "would reject most of them" is half true: of 13 generator outputs run through the strict grammar, 7 pass and 6 do not. Proposed: "and holding it to the grammar would reject the shapes several tools emit, such as cobra's helper functions and `just`'s second stage, for no gain." The decision stays locked.
6. **The parked row on hooking** (line 101) reads as if calling `TabExpansion2` were out; the locked 2.0 rule is about hooking, replacing, and touching options (`about_Completer_Sets` lines 395 to 399), and `Test-CompleterRegistration` calls it. Proposed idea: "Anything that hooks PSReadLine key handlers, replaces `TabExpansion2`, or changes PSReadLine options"; reason: "PSReadLine neutrality is a locked 2.0 decision." Drop the sentence about Measure-Completer from that row; edit 2 gives the reason.
7. **Milestone 3, "Public type names and property order stay as 3.0 defined them"** (line 82): proposed "Public type names stay as 3.0 defined them and property order as 3.x left it; properties are only ever appended."
8. **Milestone 3's surface criterion** (line 92): "plus whatever 3.2 added" becomes "and Measure-Completer from 3.2".
9. **"Where 3.0 leaves us":** the surface and diagnostics rows are stale after 3.2.0; refresh or date them.

## 11. What stays exactly as in 3.1.0

- Every call that uses no new parameter or command, except the two trusted-tier changes of section 5, section 4's texts, which no 3.1.0 record can meet, and the empty `Generator` on every `CompleterRegistration`.
- `Register-Completer` without `-FromGenerator`: sets, binding, per-target writes, and messages.
- The strict tier, the grammar and its messages, `Test-CompleterScript`, and every set command.
- `Test-CompleterRegistration`, still through `TabExpansion2`.
- The help probe and `New-CompleterScript`: the probe still ignores the exit code and falls back to standard error.
- Lazy loading at the prompt, and engine access.
- The other public types, and every 3.0 property of `CompleterRegistration` in its 3.0 order.

## 12. Acceptance criteria

Run rules as in milestone 1 (`milestone-1-spec.md` section 13): each check in its own `pwsh -NoProfile` process against the branch build, asserting `ModuleBase` first; Pester in its own process; PS_Completers only through a scratch clone; "3.1.0 build" means tag v3.1.0 extracted with `git archive` and compiled. In addition:

- **Generator fixtures** are `pwsh` scripts under `tests/Fixtures`, run by the suite's `pwsh` in the `&` form, printing hand-written scripts in four shapes: clap (inline `-Native` block, `using namespace`), cobra (block in a typed variable, two helpers, no `-Native`), `just` (sets an environment variable, pipes a second script to `Invoke-Expression`), and typer (`Import-Module PSReadLine`, `Set-PSReadLineKeyHandler`). No tool's output is committed. A fixture writes a marker recording its arguments, working directory, `NO_COLOR`, and standard input; a printed script can write a second marker.
- **Real tools** are used only in check 29.

### Roadmap exit criteria, expanded

1. **Measure a command.** For a fixture command `catool` with a native completer and parameter completers for `-Name` and `-Mode`, `Measure-Completer -CommandName catool` returns three records, in the order native, `Mode`, `Name`, each with `State`, `ElapsedMilliseconds`, `ResultCount`, and `Error`; piped to `Sort-Object ElapsedMilliseconds -Descending` it sorts. On the owner's machine after the profile's set import, `Measure-Completer -CommandName git` returns one record per `git` target and none for `git.exe`.
2. **Register a generator.** `Register-Completer -CommandName clapdemo -FromGenerator "& '$pwsh' -NoProfile -File '$fixture'" -PassThru -Verbose` returns one record: Active, Managed, `Trusted` `$true`, empty `ScriptPath`, `Generator` equal to the string; the verbose stream holds the lines of sections 3.2 and 3.9 in order, with PowerShell's own `ShouldProcess` verbose line between `Resolved` and `Ran`. `Unregister-Completer -CommandName clapdemo -Native` removes it. On the owner's machine the roadmap's `rustup` line does the same.

### Measure-Completer

3. **Binding and output.** `Get-Command Measure-Completer -Syntax` shows section 2's four sets, `Command` the default. `-CommandName catool` binds `Command`, with `-Native` `Native`, with `-ParameterName Name` `CommandParameter`; `Measure-Completer catool -Native` is a binding error. `Get-Completer -CommandName catool -Native | Measure-Completer` binds `InputObject` and returns one record. A Stale record and its Conflicted twin piped together give one record; `-CommandName catool, catool` gives three. In `Measure-Completer -CommandName catool | ForEach-Object { ... }`, the script block sees the first record before the second target's completer has been called (a counter).
4. **Derivation equals the engine.** With fixture completers that store what they receive, for every line and cursor of appendix A, runs 2 and 7, where the engine calls the completer, `Measure-Completer -InputText <line> -CursorPosition <n>` passes the same word, command extent text, and cursor as `TabExpansion2 -InputScript <line> -CursorColumn <n>`; where the engine does not, `Measure-Completer` refuses with the section 2.2 text that names the case, except the lines section 2.2 lists as measured anyway, and except `probetool "a$x"`, which the engine completes and section 2.2 refuses. Every row runs on every leg, `probetool.exe`, `PROBETOOL`, and `probetool.cmd` included; the one Windows-only row, `C:\x\probetool.exe a`, is skipped on Linux and macOS with the reason `a drive-letter path names a program only on Windows`. The three dash forms of run 7 for a parameter target give: `-Name --` and `-Name:--` the word `--`; `-Name "-"`, `-Name '-'`, ``-Name `-``, `-Name:-`, and `Invoke-TestTool "-"` the lone-dash text; `-- -Name`, `-- a`, and `-Name -- b` the after-`--` text. Without `-InputText` the native fixture gets `''`, `'catool'`, and 7, and the parameter fixture the word `''` and `$parameterName` `Name`.
5. **Fake bound parameters.** `Invoke-CaTool -Other 5 -Flag -Name a` gives `Other = 5` (`Int32`), `Flag = $true`, `Name = 'a'`; `-Flag:$false` gives `Flag = $false`; `-Other $true`, `-Other $null`, and `-Other 1,2` give `$true`, `$null`, and the array; `-Other $x` and `-Other (1+1)` give `Name` only; the alias `icat -Name a` gives `$commandName` `Invoke-CaTool`.
6. **Refused lines.** `-CursorPosition` without `-InputText`, a cursor past the end, no command at the cursor, the cursor on the command name, `catool (sub)`, and `catool "a$x"` each fail with their text, measuring nothing. `-InputText 'other a'` gives one runs-not error per target, another matching target is still measured, and a Pending target stays Pending. An alias of `catool` does not run the native target, and a module-qualified `Invoke-CaTool` does not run the parameter target; `Invoke-CaTool -Name` and `Invoke-CaTool -` refuse the `-Name` target with the parameter-name text, `Invoke-CaTool -Name "-"` with the lone-dash text, and `Invoke-CaTool -- -Name` with the after-`--` text, each as a per-target error.
7. **Missing and refused targets.** `-CommandName nope -Native` gives one `CompleterMeasureFailed` error, `InvalidOperation`, target object `nope`, `$?` false, and with `-ErrorAction Stop` stops the call. `-CommandName nope` gives the for-the-command text. One missing and one registered target give one error and one record. A bare-key input object gives the resolver's text, target object the input. On 7.6 and later, a `-NativeFallback` record gives the fallback refusal. `-Verbose` writes a `Measured` line per target.
8. **States.**
   - Active: called once (a counter), `LoadMilliseconds` `$null`. After `Reset-Completer` and a reload replace the live entry, a record piped from before calls the live entry, not the block on the record.
   - Pending, a lazily registered trusted script with a 120 ms top-level sleep and two targets: `State` Pending, `LoadMilliseconds` 120 or more, `ElapsedMilliseconds` below it; both targets Active afterwards; measuring both in one call reports the second as Active without `LoadMilliseconds`.
   - Pending whose script throws: `LoadMilliseconds` set, `Error` equal to the new `LoadError`, `ElapsedMilliseconds` and `ResultCount` `$null`, and `Get-Completer` shows Failed.
   - Pending whose trusted script unregisters its own target: the did-not-activate text, nothing called.
   - Failed: nothing loaded or called, `Error` equals `LoadError`, and `LoadError` is unchanged.
   - Stale and Failed, each after `Register-ArgumentCompleter` replaced the entry outside the module: `State` Conflicted, and the replacement's counter moves.
   - Removed outside the module: `State` Stale with its text, nothing called.
   - Discovered: called.
9. **Completer output and errors.**
   - With `$ErrorActionPreference = 'Stop'` set in the calling script and, separately, globally, a completer `Write-Error 'x'; 'after'` gives `ResultCount` 1, `ErrorCount` 1, and empty `Error`, and the call does not stop; with `-Verbose`, the wrote-an-error line.
   - `throw 'boom'` gives `Error` `boom` and `ResultCount` 0, with no error record in the caller's stream; `'first'; Write-Error 'stopped' -ErrorAction Stop` gives `Error` `stopped`, without the Stop wrapper; a `break` that leaves the completer gives `ResultCount` 0 and an empty `Error`.
   - For the `Write-Error` and `throw` completers, `$Error` grows by the completer's errors while `-ErrorVariable` and the caller's error stream stay empty.
   - `Write-Host`, `Write-Warning`, and `Write-Information` from the completer reach the host, warning, and information streams.
10. **Counting.** Each list gives this `ResultCount` and `DiscardedCount` on every engine, with `ErrorCount` 0, an empty `Error`, and no warning:
    - `'aa', [CompletionResult]::new('cc'), 5, $null`: 3 and 1; the same with `''` in place of `$null`: 3 and 1; with both: 3 and 2; `,@('n1', 'n2')`: 1 and 0; nothing written: 0 and 0; `throw`: 0 and 0;
    - a single `''`, a single `$null`, a single `[pscustomobject]''`, and a single `''` given a non-empty ETS `ToString`: 0 and 1;
    - `'zz'` and an object whose `ToString()` throws: 1 and 1.
    - On PowerShell 7.7 and later, run where the file-name fallback finds nothing, `ResultCount` equals the number of matches `TabExpansion2` returns from the same completer for each list but the last, for which `TabExpansion2` throws. In a directory with one file, the lists of only discarded items other than a single `$null` or single `''`-based item (`$null, ''`; `,@()`) give that file as `TabExpansion2`'s match, and the single ones give none.
    - On PowerShell 7.4 to 7.6, `TabExpansion2` throws for every list with `$null` (innermost exception `NullReferenceException`), for every list with an empty item and no `$null` (`ArgumentNullException`), and for the `ToString()` list; it gives one match of the ETS text for the single `''` with a non-empty `ToString`; and it equals `ResultCount` for the lists with none of these.
11. **Timing.** A completer sleeping 50 ms gives `ElapsedMilliseconds`, a `double`, of 50 or more.
12. **Record and view.** `[CompleterActions.CompleterMeasurement]` has section 2.5's properties in order with those types; the `OutputType` is that type; table output has the header `Command Parameter State Load (ms) Elapsed (ms) Results Discarded Error`, shows a time of 12.3456 as `(12.3456).ToString('0.00')` gives it in the current culture, and leaves `Load (ms)` and `Discarded` blank when `$null`; the check passes under any culture.
13. **Neutral.** Around measuring an Active and a Pending target, `Get-PSReadLineKeyHandler -Bound -Unbound` is identical, and the Active target's runtime entry is the same object before and after.

### Register-Completer -FromGenerator

14. **Binding and splitting.** `-CommandName x -FromGenerator g` binds `Generator`; `-FromGenerator g` alone is a missing-mandatory error; adding any parameter section 3 excludes is a binding error; a piped object with `CommandName` does not bind `Generator`. Each string of section 3.1's table reaches its program with those arguments. An empty string, `a; b`, `a | b`, `a > f`, `. tool x`, `tool a &`, `tool --% a b`, `rustup $env:X`, `tool "a$x"`, `tool @(1)`, `tool -s:powershell`, and `"C:\Program Files\x.exe" completion` each fail with section 3.1's text and reason, writing no marker.
15. **Resolution.** An unknown name fails with the not-found text. A function and an alias named like the program, with no application of that name, give the not-found text and are not called. On Windows legs a `.cmd` on the test `PATH` fails with the resolver's reason and no `-HelpText` advice; elsewhere skipped with the reason `the .cmd rule exists only on Windows`.
16. **Running.**
    - The marker shows the temporary directory, `NO_COLOR=1`, and an empty standard input.
    - Exit 1 with five standard error lines fails with the exit-code text, ` It wrote: `, and the first three joined with ` / `; a 600-character line is cut to 500.
    - Blank standard output fails with the no-script text; 1048577 bytes fail with the cap text, and exactly 1048576 bytes of a valid script register; UTF-16 LE with a byte-order mark registers; a valid script plus a standard error line registers with one warning.
    - A generator that sleeps 10 seconds fails with the deadline text in about 5; one that leaves a child holding standard output fails with the held-output text.
    - No failing case registers anything.
17. **Checks before running.** A printed bash script fails with the parse-error text. Scripts that write a second marker and then define `function TabExpansion`, `filter TabExpansion2`, `function script:TabExpansion2`, or `function global:x` fail with their texts and no second marker exists. `Write-Output 'hello'` fails with the calls-neither text and prints nothing; a script calling `iex` and one calling `Register-ArgumentCompleter` pass this check. Scripts that register, write a second marker, and contain `break outer` or `continue outer` with no loop labeled `outer`, at the top level or inside the completer, or `break $label`, fail with item 5's text, register nothing, and write no second marker; called inside the caller's `:outer foreach ($i in 1..3)`, all three passes run to their end. A script whose `:outer foreach` loop holds `break outer` registers. Scripts that register and then reach an unlabeled `break`, an unlabeled `continue`, or `exit 7` at the top level register what they recorded, and statements after it do not run.
18. **Capture shapes and the module afterwards.**
    - The clap, cobra, `just`, and typer fixtures each register one native target, and `Test-CompleterRegistration -Native -TargetOnly` returns the completions each script defines, through its helpers for cobra.
    - A script calling each of the six neutralised commands twice writes six warnings, one per command; `Get-PSReadLineKeyHandler -Bound -Unbound` and `Get-PSReadLineOption` are unchanged; `Set-Alias -Name zzca -Value Get-Date -Scope Global` leaves no `zzca`; an alias set without a scope works inside its completer.
    - A captured completer that writes a non-terminating error and then a match returns the match through `Test-CompleterRegistration -TargetOnly`; a captured completer that calls `Register-ArgumentCompleter` at tab time registers through the real cmdlet.
    - After every fixture, no global function or alias is added and the functions of the CompleterActions module are the same.
19. **Capture failures.** A printed script that throws, one that writes a non-terminating error, and one that registers nothing fail with their texts, and the module registers nothing for their names; a statement-terminating error (a binding error) shows its own message without the Stop wrapper. A script that sets `$ErrorActionPreference = 'Continue'`, and one that sets it to `'Stop'`, at the top level fail with the read-only text of section 3.4. The `just` fixture made to fail in its second stage, and one that sets an environment variable and registers nothing, leave the variable as it was before the call.
20. **Targets.** A fixture registering `cademo` and `cademo2` natively, `cademo -Mode`, `-ParameterName Shared` alone, and a native fallback: `-CommandName cademo` registers `cademo` only, with four not-named verbose lines; `-CommandName cademo2, cademo -PassThru` returns `cademo2` then `cademo`; `-CommandName cademo, cademo` registers one; `-CommandName CADEMO` stores `CADEMO`; `-CommandName cademo3` fails listing `'cademo'`, `'cademo2'`, `'cademo' / 'Mode' (parameter)`, `'Shared' (every command)`, and `(native fallback)`.
21. **All or none, again, -Force.**
    - With an unmanaged entry for `cademo2`, `-CommandName cademo, cademo2` fails with the runtime-registration text and `cademo` is not registered.
    - With the second target's runtime write made to fail, the first target's earlier state is restored.
    - The same call twice returns equal records with `-PassThru`, and the runtime entries are the objects of the first call.
    - With the printed completer text changed, with another generator string for the same program, and over a Stale generator record, the call fails with the existing texts; `-Force` replaces the targets.
    - Over a `Register-Completer -ScriptBlock` record it fails without `-Force` and replaces with it.
22. **Trusted recorder.** `Import-CompleterScript -Trusted` on the cobra fixture's script saved to a file returns one native record that completes as the pasted script does; without `-Trusted` it fails with the grammar's missing-kind finding, as in 3.1.0. `-ParameterName p` without `-CommandName`, and `-NativeFallback`, fail with section 5's texts. Each trusted fixture under `tests/Fixtures/ImportCompleterScript`, the `-ParameterName` array fixture included, gives the records the 3.1.0 build gives.
23. **-WhatIf and -Confirm.** In a child process `-CommandName clapdemo, clapdemo2 -WhatIf` prints one line, `What if: Performing the operation "Register completers from the output of '<path> <arguments>'" on target "clapdemo, clapdemo2".`, writes no marker, and registers nothing; a refused string and an unknown program fail under `-WhatIf` with their texts. Declining `-Confirm` writes no marker.
24. **The record.** Check 2's record has every property of section 3.6, `ImportModule` neither `$null` nor CompleterActions. After `Register-ArgumentCompleter` replaces its entry outside the module, `Get-Completer` returns it Stale with `Generator` kept.
25. **The other commands.** On a generator record: `Get-Completer -State Active` returns it; `Test-CompleterRegistration -TargetOnly` and `Measure-Completer` work; `Reset-Completer` writes one `CompleterResetFailed` with section 4's text, naming both targets of a two-target generator, and its suggested line for an `&`-form generator runs as printed; `Export-CompleterSet` without input warns and leaves it out, and given it fails with section 4's text; `-Native -ScriptBlock { } -Force` replaces it with an empty `Generator`; piped to `Register-Completer -Force` it gives `Generator` empty and `Trusted` `$false`, and piped without `-Force` over itself it is kept as it is; `Unregister-Completer` removes it. For a generator record whose runtime entry was removed outside the module (Stale, no runtime entry), `Reset-Completer` gives the generator text, not the stale text; for one whose entry was replaced outside the module, it gives the existing `-AllowUnmanaged` text.

### Documentation, surface, and gates

26. **Help.** From the build, `(Get-Help Measure-Completer).Synopsis` is section 2's text with three examples; `Get-Help Register-Completer -Parameter FromGenerator` resolves and the syntax shows the `Generator` set; `about_Import_Completers` holds both new section headings.
27. **Surface.** 13 functions and no alias. The 12 functions of 3.1.0 have the 3.1.0 build's parameters and sets, except `Register-Completer`'s `Generator` set. The namespace's types and property lists equal 3.1.0's except `CompleterMeasurement` and `Generator`; the assembly version is 3.0.0.0. `(Get-Module CompleterActions).Version` is 3.2.0, with `Prerelease` `preview1` on the preview release commit and none on the stable one, each checked before its tag.
28. **PSReadLine.** The existing snapshot tests pass, and a new one asserts identical `Get-PSReadLineKeyHandler -Bound -Unbound` across `Measure-Completer` and every check 18 fixture.
29. **Runtime validation on the owner's machine.** Each installed generator of appendix A, run 3, registers with `Register-Completer -CommandName <tool> -FromGenerator '<generator>'`, and `Test-CompleterRegistration -TargetOnly` on its line returns at least one match from the target, with the key handlers unchanged; `pip completion --powershell` and `gh completion -s bash` fail with their texts; `Measure-Completer -CommandName git` returns its records after the profile's set import. Recorded in `docs/roadmap-4.0/validation/milestone-2-runtime.md`.
30. **PS_Completers.** In the scratch clone, its Pester suite passes with the branch build first on `PSModulePath`, and strict `Import-CompleterScript` imports every script, as under 3.1.0.
31. **Performance.** Section 7's ratio and reported times are in the pull request with the pwsh version, OS, and commit.
32. **Suite, lint, CI.** The suite passes locally in its own process; `Invoke-ScriptAnalyzer` over `./src` and `./tests` with the repository settings returns nothing; `dotnet build` of the core has zero warnings; all eight CI legs are green.

### Rules not checked, and why

- **A generator that cannot be started** (section 3.2), on Windows: no file passes the resolver there and then fails `Process.Start` reliably. On Linux and macOS a file on `PATH` without the execute bit does, and check 16's test uses it there.
- **A blocking completer and Ctrl+C** (section 2.3): needs an interactive host.
- **Compilation cost in the first call** (section 2.3): a timing that varies by machine; check 11 shows the timer.
- **The known limits of section 3.10:** they are statements of what is not protected; a check would assert that a hole exists.
- **Constrained language mode** (section 3.10): not run.

## 13. Questions for the owner, answered 2026-12-06

The owner answered every question as recommended on 2026-12-06. The body is written to those answers; the alternatives are kept as the record of what was not chosen. Later rulings are recorded in section 14 and written into the body.

1. **The `Generator` property.** The roadmap says the generator command is recorded on the record, so a property is needed; what is open is its name and position.
   - Recommendation: a string `Generator` appended last on `CompleterRegistration`. The pinned property list changes (section 9); the default view is unchanged, so it shows with `Select-Object *` or `Format-List`; the roadmap's milestone 3 sentence on property order changes (section 10, edit 7).
   - Alternatives: another name, such as `GeneratorCommand`; or a position before `ImportModule`, which reorders 3.0's properties.
2. **The `Command` parameter set of `Measure-Completer`.** The roadmap asks for the target contract of `Reset-Completer`, under which its own exit criterion cannot bind.
   - Recommendation: add the `Command` set as the default, so `Measure-Completer -CommandName git` measures every target of the command.
   - Alternative: keep the three sets and change the exit criterion to `Get-Completer | Where-Object CommandName -eq git | Measure-Completer`.
3. **Error preference during the measured call.**
   - Recommendation: run every completer under `Continue`, so a non-terminating error stays non-terminating and is reported on the record. Under a global `Stop` this differs from the engine, which returns no matches from such a completer; the help says so.
   - Alternative: imitate the engine: use the global preference, shielded only from the caller's local one, so a global `Stop` gives `Error` and `ResultCount` 0.
4. **The trusted recorder.**
   - Recommendation: `Import-CompleterScript -Trusted` uses the same recorder (section 5), so a cobra-shaped trusted script imports instead of failing misleadingly. Two trusted-tier behaviours change, under Changed. The neutralised commands, the `Stop` preference, and the clean-up stay `-FromGenerator`-only.
   - Alternatives: a recorder for `-FromGenerator` alone; or share the neutralised commands too, which could break a trusted script that imports a module today.
5. **`-CommandName` with `-FromGenerator`.**
   - Recommendation: mandatory, naming native targets the script must register, with nothing else registered, as the trusted lazy form requires explicit targets; a generator that also registers `git` cannot take over `git`'s completer through the module.
   - Alternative: optional, registering everything the script registers when omitted.
6. **`Reset-Completer` on a generator record.**
   - Recommendation: refuse, printing a `Register-Completer ... -Force` line that runs as written (section 4). `Reset-Completer` returns a record to Pending; an eager generator record has no Pending form, so re-running would give the command a second, synchronous meaning, or be the lazy form decided against on 2026-12-05.
   - Alternative: re-run the generator, replace the named targets' blocks, keep them Active, and on failure report `CompleterResetFailed` and keep the old block.
7. **`Export-CompleterSet`.**
   - Recommendation: without input, leave generator records out with a warning each; given one, fail with a text that names the generator.
   - Alternative: silent, as for script-block records, and today's text for a piped one.
8. **All or none.**
   - Recommendation: `-FromGenerator` only; its targets share one capture module, and half a generator has no use.
   - Alternative: every `Register-Completer` form, which changes a 3.1.0 multi-name call's failure and the help's "each target is updated transactionally".
9. **PSReadLine and session commands in a generated script.**
   - Recommendation: neutralise them with a warning, so typer tools register and the session is unchanged.
   - Alternative: refuse the output, which refuses every typer script.
10. **The static refusals of section 3.3** (`TabExpansion` and `TabExpansion2` definitions, `global:` functions, and text that calls neither `Register-ArgumentCompleter` nor `Invoke-Expression`).
    - Recommendation: keep all three; they stop `pip`'s script and non-PowerShell text before anything runs, at no cost to the 13 working generators.
    - Alternative: parse errors only, leaving the rest to the capture's outcome.
11. **Admitting `Invoke-Expression` in generated text.**
    - Recommendation: admit it, so `just` registers, and say in section 3.10 that text run through it skips every check.
    - Alternative: refuse text that calls it, and tell `just` users to save its second stage and register that file.
12. **A non-terminating error during capture.**
    - Recommendation: fail the call, since a script that errors while it defines its completer may leave it half-defined.
    - Alternative: register anyway and write each error as a warning, as the profile line `| Invoke-Expression` would register despite one.
13. **The same generator again.**
    - Recommendation: the new rule of section 3.7: same `Generator` and same completer text is a no-op, so a profile dot-sourced twice does not fail.
    - Alternative: today's rule, under which every re-run needs `-Force`, because each capture binds to a new module.
14. **Restoring environment variables after a failed capture.**
    - Recommendation: restore them (section 3.7), so a failed `just` capture does not leave `just` printing its script for the rest of the session.
    - Alternative: leave them, as everything else the text did is left.
15. **`.cmd` shims on Windows.**
    - Recommendation: keep the help probe's refusal in 3.2.0; the user names the console `.exe` behind the shim when there is one.
    - Alternative: allow `.cmd` for generators only, run through `cmd.exe /d /c`, with `cmd.exe`'s argument quoting as a stated risk.
16. **The generator's deadline.**
    - Recommendation: the help probe's 5 seconds, no parameter; the slowest generator took 859 ms, and a hanging one (`claude completion powershell`, research probe) costs a profile 5 seconds.
    - Alternative: `-TimeoutSeconds` in the `Generator` set.
17. **Matches on the measurement.**
    - Recommendation: `ResultCount` only; `Test-CompleterRegistration -TargetOnly` shows matches.
    - Alternative: a `Results` property with the output collection.
18. **Repetition.**
    - Recommendation: one call per target, reported as measured.
    - Alternative: `-Iterations` with mean, minimum, and maximum, and a warm-up switch.
19. **A timeout for a measured completer.**
    - Recommendation: none. The module has no in-process timeout, and a module-bound lazy stub was not shown to work in a second runspace.
    - Alternative: `-TimeoutSeconds` with each call in its own runspace, after proving the stub works there.
20. **ShouldProcess on `Measure-Completer`.**
    - Recommendation: none, as on `Test-CompleterRegistration`, which also loads Pending targets; the help says so.
    - Alternative: `SupportsShouldProcess` at `ConfirmImpact` `Low`, so `-WhatIf` lists what would load.
21. **A Stale or Failed target replaced at runtime.**
    - Recommendation: call the live entry and report Conflicted, as that is what the prompt runs.
    - Alternative: call nothing and report the managed state.
22. **A target with no registration.**
    - Recommendation: a non-terminating `CompleterMeasureFailed` error, as `Reset-Completer` reports, so every record stands for something registered.
    - Alternative: a record with `Error` set, which needs a state the enum lacks.
23. **The roadmap edits of section 10.**
    - Recommendation: in the commit that accepts this spec, as for milestone 1.
    - Alternatives: at the preview release, or by the owner's hand.

## 14. Changes after acceptance

Each entry says what changed, where the body now carries it, and why. The body is the rule; this section is the record.

### 14.1 ResultCount and DiscardedCount (the owner's ruling, 2026-12-06)

Why: found by the first CI run and the whole-branch review. Section 2.3 said `ResultCount` is "the number of matches the engine makes" of the completer's output. That is not true of every engine:

- PowerShell 7.7 discards an output item that is `$null`, and an item that is not a `CompletionResult` and whose text is empty; the rest become matches.
- PowerShell 7.4 to 7.6 do not discard them. A `$null` item raises a `NullReferenceException` and an empty item an `ArgumentNullException` inside `CommandCompletion.CompleteInput`, outside its `try`, so the whole completion fails and the prompt offers nothing from that completer (engine source, `CompletionCompleters.InvokeScriptArgumentCompleter`, tags v7.4.22, v7.5.13, v7.6.10 against v7.7.0).

The owner ruled that `Measure-Completer` reports this instead of hiding it. What changed: `ResultCount` became the number of items PowerShell 7.7 turns into matches, the same on every engine; `DiscardedCount` (`int?`, after `ResultCount`, `$null` exactly when it is) and the view's `Discarded` column were added; the help names 7.7 wherever it states a count; and nothing else changed (no warning, no new parameter or error, `ErrorCount` and `Error` as before). Where it now stands: section 2.3 ("Results"), section 2.5 (table and view), checks 10 and 12.

### 14.2 The owner's rulings of 2026-12-07, and the body brought up to the implemented code

Rulings, numbered as the owner numbered them:

- **1.** An output item whose `ToString()` throws counts in `DiscardedCount`. PowerShell 7.7 and 7.4 to 7.6 call it without a guard and fail the completion, so it is never a match. Section 2.3; check 10.
- **2.** Generated text with a `break` or `continue` whose label no enclosing loop in the text defines is refused before it runs (item 5 of section 3.3; check 17). Before, such a statement left `Register-Completer` with no error and no output and ended or skipped the caller's loop. An unlabeled one, or `exit`, at the top level ends the text (section 3.3). It stays possible through `Invoke-Expression` (section 3.10).
- **3.** `$ErrorActionPreference` is `Stop` and read-only while the text runs. Section 3.4; check 19.
- **4.** Fold everything into the body, in place; this section becomes a change record.
- **5.** `Measure-Completer` leaves the completer's errors in `$Error`. Section 2.3; check 9.
- **9.** The view formats times with the current culture, and its check passes under any culture. Section 2.5; check 12.
- **10.** Check 4's rows run on Linux except the one Windows path. Check 4.
- **13, 14.** On 7.7, when every item is discarded, the prompt falls back as for a completer that writes nothing, except for a single `$null` or a single item whose base object is `''`; that single item is discarded on every engine as 7.7 discards it, although 7.4 to 7.6 make a match of its text when the text is not empty. Section 2.3; check 10.
- **15.** The three dash forms for a parameter target follow the engine: `-Name --` is measured, a quoted, escaped, or attached lone dash and an element after `--` are refused. Section 2.2; checks 4 and 6; appendix A, run 7.
- **6, 7, 8, 11, 12, 16** are plan and release matters with no spec rule. The counting cost of ruling 6 (about 21 microseconds per item that is not a `CompletionResult`) falls outside `ElapsedMilliseconds` and contradicts no statement of section 7.

Rulings 1, 2, 9, 10, and 15 describe behaviour or tests that the branch at `8b927db` does not have yet.

Corrections from the implemented code. Where the code follows the engine or a review fix that the final reviews accepted, the body now states the code's behaviour (ruling 4): section 2.2 (rule 2's nested command, rule 3's open comma and parameter part, rule 4's word as the engine's value, the here-string, subexpression, and hashtable refusals, the empty `-InputText`, the past-the-end text's prefix, the bare lone `-`, the module-qualified name, and the full list of lines measured anyway); section 2.3 (the error a `Stop` preference stopped on, a `break` that leaves the completer); section 2.4 (the did-not-activate state words); section 2.6 (the target object and `-ErrorVariable`); section 3 (an empty `-FromGenerator` binds); sections 3.1 to 3.5 and 3.7 to 3.10 (the reason texts, the excerpt's trim and surrogate cut, the check order and names, the warning order, the alias scopes, the clean-up, the last block, the restore's scope, the verbose formats, two known limits); section 4 (`Trusted` of a piped generator record, `Reset-Completer` on a Stale generator record); section 8 (what CI proved, and the runners' `pwsh` path, which holds no space); and checks 2, 4, 6, 7, 9, 16, 17, 19, and 25 and the list of rules not checked.

## Appendix A. Probes behind this spec

2026-12-05, PowerShell 7.7.0, `pwsh -NoProfile -NonInteractive`, against a copy of the installed 3.1.0. The scratch scripts are not in the repository. Numbers from the research passes and the review are said to be theirs where used; the review's probes used here were re-run for this revision.

**Run 1, target sets.** A function with section 2.1's sets: with `CommandParameter` the default, `-CommandName x` fails with `MissingMandatoryParameter` (`ParameterName`); with `Command` the default it binds `Command`, and `-Native` and `-ParameterName` bind their sets. A `Get-Completer` record, all of `Get-Completer`'s output, and a `[pscustomobject]` with only `CommandName` bind `InputObject` under both.

**Run 2, the engine's arguments,** stored by a native completer for `probetool` and a parameter completer for `Invoke-TestTool -Name`, through `TabExpansion2`. The cursor passed was always the one given.

| Line | Cursor | Word | Command passed |
| --- | --- | --- | --- |
| `probetool ` | 10 | (empty) | `probetool` |
| `probetool sub ab` | 10, 14 | (empty) | `probetool sub ab` |
| `probetool sub ab` | 11, 12, 13 | `sub` | `probetool sub ab` |
| `probetool sub ab` | 15, 16 | `ab` | `probetool sub ab` |
| `echo 1; probetool sub ab` | 24 | `ab` | `probetool sub ab` |
| `probetool sub \| Out-Null` | 11, 13 | `sub` | `probetool sub` |
| `probetool sub  ` | 15 | (empty) | `probetool sub` |
| `probetool "a b` / `probetool 'a b` | 14 | `"a b"` / `'a b'` | the line |
| `probetool 'a b'` | 15 | `'a b'` | the line |
| `probetool --opt=val` | 19 | `--opt=val` | the line |
| `probetool -x` | 12 | `-x` | the line |
| `probetool -x:val` | 16 | `val` | the line |
| `probetool a,b` | 13 | `b` | the line |
| `probetool 5` | 11 | `5` | the line |
| `probetool a 2>&1 b` | 18 | `b` | the line |
| `probetool "a$x"` | 15 | `"axval"` | the line |
| `probetool.exe a`, `C:\x\probetool.exe a`, `PROBETOOL a`, `probetool.cmd a` | end | `a` | the line |
| `probetool $x`, `probetool @x`, `probetool a$x`, `probetool (sub)`, `probetool {a}` | end | not called | |
| `probetool a > f` | 15 | not called | |
| `probetool a; `, `probetool a \| `, `probetool sub # c` | end | not called | |
| `probetool sub ab` | 4 (in the name) | not called | |
| `pt a` (`pt` an alias of `probetool`) | end | not called | |
| `Invoke-TestTool -Name ab` | 24 | `ab` | the line |
| `Invoke-TestTool -Name:ab` | 24 | `ab` | the line |
| `Invoke-TestTool -Other x -Name ` | 31 | (empty) | `Invoke-TestTool -Other x -Name` |
| `Invoke-TestTool -Name`, `Invoke-TestTool -Na` | end | not called | |
| `Invoke-TestTool -Name a -Name b` | end | not called (measured anyway, section 2.2) | |
| `Invoke-TestTool -Other x` | end | not called for `-Name` (measured anyway) | |

`$fakeBoundParameters` from the engine: `-Other 5 -Flag -Name a` gave `Other = 5` (`Int32`), `Flag = True`, `Name = a`; `-Flag:$false` gave `False`; `-Other x -Name ` gave `Other` only; `$true`, `$null`, `1,2`, `1.5`, `$x`, `(1+1)`, `@(1,2)`, `$env:OS` gave their values; `(Get-Date)` and `"s$x"` were left out. `StaticParameterBinder` bound the same names except `-Flag:$false`; `SafeGetValue` evaluated the constants, `$true`, `$null`, constant arrays, and `1kb`, and refused variables and parenthesised expressions. Through the alias `itt`, `$commandName` was `Invoke-TestTool`.

**Run 3, the capture rules over the saved generator outputs,** each in its own child process: section 3.3's checks, then section 3.4's capture, registration with `Register-Completer -Native -Force`, and completion through `TabExpansion2`. Matches are all the matches `TabExpansion2` returned.

| Generator | Line | Matches | Capture ms | Notes |
| --- | --- | --- | --- | --- |
| `gh completion -s powershell` | `gh pr ` | 18 | 41.6 | cobra |
| `kubectl completion powershell` | `kubectl ` | 45 | 19.4 | cobra |
| `docker completion powershell` | `docker ` | 72 | 18.5 | cobra |
| `rustup completions powershell` | `rustup ` | 26 | 24.2 | clap |
| `uv generate-shell-completion powershell` | `uv pip ` | 46 | 65.7 | clap, 761,898 bytes |
| `uvx --generate-shell-completion powershell` | `uvx ` | 104 | 31.8 | clap |
| `rg --generate complete-powershell` | `rg ` | 187 | 41.8 | clap |
| `fd --gen-completions powershell` | `fd ` | 81 | 18.7 | clap |
| `ruff generate-shell-completion powershell` | `ruff ` | 24 | 23.6 | clap |
| `just --completions powershell` | `just ` | 85 | 51.5 | two stages; the count depends on the current directory (the review got 92) |
| `aimem --show-completion powershell` | `aimem ` | 28 | 33.9 | typer; `Import-Module` and `Set-PSReadLineKeyHandler` neutralised |
| `dotnet completions script pwsh` | `dotnet ` | 33 | 31.3 | clap-like |
| `codex completion powershell` | `codex ` | 69 | 36.0 | clap |
| `pip completion --powershell` | | | | refused: defines `TabExpansion` |
| `gh completion -s bash` | | | | refused: 189 parse errors |
| `cargo-binstall completions powershell` | | | | refused: calls neither (section 3.2 refuses it first, on exit code 76) |
| `Write-Output "hello"` | | | | refused: calls neither |
| empty output | | | | the prototype refused it as calls-neither; section 3.2 refuses it first as blank |

Key handlers were unchanged and no global function or alias was added in every row. The research pass ran the same outputs pasted into the global scope and got the same counts for `gh`, `kubectl`, `docker`, `rustup`, `uv`, `aimem`, `dotnet`, and `codex`.

**Run 4, binding and shadows.** With `Register-Completer`'s 3.1.0 sets plus `Generator`, every 3.1.0 form bound its 3.1.0 set or failed as before; `-CommandName rustup -FromGenerator g` bound `Generator`; `-FromGenerator g` alone gave `MissingMandatoryParameter`, and with `-Native` `AmbiguousParameterSet`; a piped object bound `InputObject`. In a module with a `Set-PSReadLineOption` function, the plain call reached the function and `PSReadLine\Set-PSReadLineOption` changed the real option.

**Run 5, the generator string.** The literal-command rule split section 3.1's strings as listed and refused the statement, pipeline, redirection, dot, variable, expandable-string, array, and attached-argument forms; `"C:\Program Files\x.exe" completion` is a parse error. `Get-Command -CommandType Application` resolved the escaped full path `C:\Program Files\Git\cmd\git.exe`. The review's probe: `5` and `1kb` are numbers; `--flag="a b"` is one word with the value `--flag=a b`; `tool a &` is a background command; `tool --% a b` gives `--%` and `a b`.

**Run 6, the engine, the error preference, and the capture's state** (this revision, and the review's probes re-run):

- `TabExpansion2`, trivial native completer on `cmd`: 21.44 ms first, then 0.83 to 1.43 ms; a direct call 0.010 to 0.020 ms; a name that resolves to nothing 175 to 212 ms (the review: `git`, `gh`, `rustup` 0.7 to 2.7 ms).
- Global `Continue`: `{ Write-Error 'x'; 'after' }` gave `after`; a throwing and an empty completer gave the directory's file names. Global `Stop`: the first gave file names too.
- A module-bound block invoked with `$ErrorActionPreference` `Continue` supplied for the call returned `after` under a local and a global `Stop`; invoked plainly under a global `Stop` it threw.
- A capture that removed its `Stop` preference, recorder, and shadows after the text ran: `{ Write-Error 'nonterminating'; 'm1' }` returned `m1`. Left in place, file names.
- A failed lazy load plus an outside `Register-ArgumentCompleter`: `Get-Completer` gave `Managed Failed` and `Discovered Conflicted`; the prompt ran the foreign entry. `-NativeFallback` appeared as a Discovered native record keyed `___ps::<native_fallback_key>@@___`.
- The review's capture probe: `Microsoft.PowerShell.Core\Register-ArgumentCompleter` wrote the live table; `$global:` and `Set-Variable -Scope Global` reached the global scope; `Set-Alias -Scope 1` made a global alias; `function global:` inside text passed to `Invoke-Expression` was defined; `& (Get-Command ... -CommandType Cmdlet)` reached the real cmdlet.

**Run 7, the engine on 7.7.0, 2026-12-07,** in a new directory, with a native completer for `probetool` and a `-Name` completer for `Invoke-TestTool` (parameters `Name`, `Other`, `Flag`), cursor at the end unless given. Rows without a command column passed the line itself.

| Line | Cursor | Engine |
| --- | --- | --- |
| ``probetool a` b`` | 14 | word `a b` |
| `probetool 'it''s'` | 17 | word `'it's'` |
| `probetool a"b c"d` | 17 | word `ab cd` |
| `probetool { probetool x }` | 24 | word empty, command `probetool x` |
| `probetool a,` | 12 | word empty |
| `Invoke-TestTool -Name:ab` | 19 | word empty |
| `Invoke-TestTool -Name:` | 22 | word empty |
| `probetool $(a)`, `probetool @{a=1}` | end | not called |
| `probetool [int]::MaxValue` | end | not called; the member is completed |
| `probetool --` | end | word `--` |
| `probetool -- -x` | end | not called |
| `Invoke-TestTool -Name --`, `Invoke-TestTool -Name:--` | end | word `--` |
| `Invoke-TestTool -Name "--"`, `-Name ---`, `-Name "-x"` | end | called with the word as typed |
| `Invoke-TestTool -Name "-"`, `-Name '-'`, ``-Name `-``, `-Name:-`, `-Name:"-"`, `Invoke-TestTool "-"` | end | not called |
| `Invoke-TestTool -- -Name`, `Invoke-TestTool -- a`, `Invoke-TestTool -Name -- b` | end | not called |
| `Invoke-TestTool -Name -- ` | end | word empty |
| `Invoke-TestTool -- `, `Invoke-TestTool --`, `Invoke-TestTool -Other --` | end | not called for `-Name` |
| `Invoke-TestTool -`, `Invoke-TestTool -Name a -` | end | not called; parameter names completed |
| `Invoke-TestTool a` | end | word `a` (positional `Name`) |

Output items, through `TabExpansion2` and through the branch build's `Measure-Completer` at `8b927db`:

| Completer writes | Engine, empty directory | Engine, directory with one file | Branch counts (results, discarded) |
| --- | --- | --- | --- |
| a single `$null`, a single `''`, a single `[pscustomobject]''` | no match | no match | 0, 1 |
| `$null, ''`; a single empty array; `$null, $null` | no match | the file | 0, 2; 0, 1; not run |
| nothing | no match | the file | 0, 0 |
| `'aa', ''` | `aa` | `aa` | 1, 1 |
| `'zz'` and an object whose `ToString()` throws | throws (`MethodInvocationException`, innermost message `tostring boom`) | not run | 2, 0, before ruling 1; 1, 1 after it |

That throwing item also added two entries to `$Error` through `Measure-Completer`. Under the de-DE culture the view showed 12.3456 as `12,35`. The module-qualified row of section 2.2 and the here-string row are the reviews' probes, not re-run here.
