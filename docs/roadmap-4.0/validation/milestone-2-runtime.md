# Milestone 2 runtime validation (WP8, spec section 12, checks 1, 2, 22, 27, 29, 30)

Run on 2026-12-07 at branch commit `6303636` (`feat/3.2.0-diagnostics-and-generators`), pwsh 7.7.0 from the Microsoft Store (.NET 11.0.0) on Microsoft Windows 11 Pro 10.0.26300, not elevated, dotnet SDK 10.0.404, PSReadLine 2.4.5, Pester 6.3.0, PSScriptAnalyzer 1.25.0, InvokeBuild 5.14.23. The branch build reports `ModuleVersion` 3.1.0 with no `Prerelease` (section 9: the version is stamped by the release commit) and loads `CompleterActions.Core.dll` 3.0.0.0. The 3.1.0 build is tag `v3.1.0` (`c898d6a`) extracted with `git archive` into `C:\Users\Trent\AppData\Local\Temp\m32\scratch\wp8\v3.1.0\CompleterActions` and compiled there with `Invoke-Build -Task compile`, never the gallery copy.

`<scratch>` is `C:\Users\Trent\AppData\Local\Temp\m32\scratch\wp8`, outside the repository; `<repo>` is the integration worktree `C:\Users\Trent\AppData\Local\Temp\m32\INT\CompleterActions`; `$module` is `<repo>\build\CompleterActions`; `<v3.1.0>` is `<scratch>\v3.1.0\CompleterActions\build\CompleterActions`. Every row ran in its own `pwsh -NoProfile -File <scratch>\<row>.ps1`, each of which began with `Import-Module -Name "$module\CompleterActions.psd1" -Force` and an assertion that `(Get-Module CompleterActions).ModuleBase` equals `$module`, printing `ModuleBase OK: ...`, and each ended by listing the loaded `CompleterActions` modules, which was only the build under test. The one exception is row 9, which imports by name and asserts the resolved base itself. The harness scripts and their logs are scratch files and are not committed.

The real generators ran only in throwaway child processes, never in a session that was kept, and never with the owner's installed module or profile: the module path was the one `-NoProfile` gives, with `<repo>\build` imported by path. Row 2 is the one place the owner's installed PS_Completers module is read (as the owner's profile line does) and nothing is written to it. No `npm`, `pnpm`, or `claude` completion was run. PS_Completers was read through the scratch clone `<scratch>\PS_Completers`, made with `git clone C:\Users\Trent\OneDrive\Documents\PowerShell\Completers <scratch>\PS_Completers` (`master` at `a5a7d93`, 176 `*_completer.ps1` scripts); the Pester run left one untracked `testResults.xml` in it.

Tool versions on the machine (all first on `PATH` as shown in row 4): gh 2.106.1, rustup 1.29.3, uv 0.13.13 (and `uvx`), just 1.59.0, kubectl v1.36.1 client, Docker 29.9.3, ripgrep 15.2.0, fd 10.4.2, ruff 0.17.6, codex-cli 0.174.0, dotnet SDK 10.0.404, pip 26.3, and `aimem` from the AI Memory virtual environment.

## Summary

| Row | Check | Result |
| --- | --- | --- |
| 1 | Run steps: build, analyzer, full suite | pass |
| 2 | Check 1, owner form: `Measure-Completer -CommandName git` after the profile's set import | pass |
| 3 | Check 2, owner form: the roadmap's `rustup` line | pass |
| 4 | Check 29: 13 installed generators, a match from the target, key handlers unchanged | pass (13 of 13) |
| 5 | Check 29: `pip completion --powershell` and `gh completion -s bash` refused with their texts | pass |
| 6 | Check 22: every trusted fixture against the 3.1.0 build | pass (31 of 34 identical, 3 differ as section 5 says) |
| 7 | Check 22: the cobra fixture completes as the pasted script does; section 5's texts | pass |
| 8 | Check 27: surface against the 3.1.0 build | pass |
| 9 | Check 30: the PS_Completers suite with the branch build first on `PSModulePath` | pass (835 passed) |
| 10 | Check 30: strict `Import-CompleterScript` of every PS_Completers script | pass (176 of 176, records identical to 3.1.0) |
| 11 | The full suite with the Store `pwsh` alias first on `PATH` | pass (the run of row 1) |
| 12 | Section 8: a native fallback record is refused on 7.7.0 | pass |
| 13 | Section 8: `Stopwatch.IsHighResolution` on Windows | pass (reported) |
| 14 | Section 8: an installed 7.4 to 7.6 `pwsh` | not run, none installed |
| 15 | Section 8: the owner's WSL | not run, no `pwsh` in either distribution |
| 16 | Section 8: a measured completer calling `Read-Host`, and Ctrl+C | not run, owner |
| 17 | Section 8: constrained language mode | not run, owner |

13 rows passed, 0 failed, 4 not run.

## Row 1: run steps

Three processes, in order, from `<repo>`, through the plan's runner (`tools\start-gate.ps1` and `wait-gate.ps1`, which runs exactly these three commands in separate processes, started with no `pwsh` holding the branch's `lib\CompleterActions.Core.dll`):

```powershell
pwsh -NoProfile -Command "Invoke-Build -Task build"
pwsh -NoProfile -Command "Invoke-ScriptAnalyzer -Path ./src -Recurse -Settings ./PSScriptAnalyzerSettings.psd1; Invoke-ScriptAnalyzer -Path ./tests -Recurse -Settings ./PSScriptAnalyzerSettings.psd1"
pwsh -NoProfile -Command '$ErrorActionPreference="Stop"; Invoke-Pester -Path ./tests -CI'   # the runner's own child runs Invoke-Pester -Path ./tests -PassThru -Output None and reads the counts
```

```text
Build succeeded. 4 tasks, 0 errors, 0 warnings 00:00:08.9075468
analyzer: no output (0 bytes in the log)
{ "build": "ok", "analyzer": "clean", "pester": { "passed": 1476, "failed": 0, "skipped": 17, "result": "Passed", "failedTests": [] }, "seconds": 1217 }
(git status --short afterwards: empty)
```

The 3.1.0 baseline is 1152 passed, 0 failed, 16 skipped; the branch adds 324 tests and one skip. The 17th skip is `Register-Completer -FromGenerator.Running the generator.fails with the could-not-be-started text for a script on the PATH without the execute bit`, a Linux and macOS case (found by re-running the five test files that changed or are new and listing the skipped tests: `CompleterGenerator`, `CompleterMeasure`, `CompleterImporter`, `CompleterClasses`, `CompleterHelpProbe`; 496 passed, 0 failed, 4 skipped, three of them baseline Linux cases). The runner restores `build/CompleterActions/CompleterActions.psd1` when only its `Generated on` comment changed; it did, and no file is left modified. Result: **pass**.

## Row 2: check 1, owner form

`<scratch>\check1-measure.ps1`, with the real `$env:PSModulePath` unchanged. It runs the profile's line, `Import-CompleterSet -Name PS_Completers -SkipInvalid -WarningAction SilentlyContinue | Out-Null` (the installed PS_Completers module is read, not changed), then `Measure-Completer -CommandName git -Verbose | Sort-Object ElapsedMilliseconds -Descending`.

```text
git first application: C:\Program Files\Git\ucrt64\bin\git.exe
Get-Completer total: 368; by State: Pending=368
> Get-Completer | Where-Object CommandName -eq git
Key CommandName ParameterName CompleterType   State Source
git git                              Native Pending Managed
> Measure-Completer -CommandName git | Sort-Object ElapsedMilliseconds -Descending
VERBOSE: Measured 'git': Pending, load 112.65 ms, call 163.99 ms, 175 results.
Command Parameter State   Load (ms) Elapsed (ms) Results Error
git               Pending    112.65       163.99     175
records: 1; Get-Completer targets: 1
records for git.exe: 0
record keys: git
target keys: git
> second call (everything now Active)
git               Active                  14.03     175
> Measure-Completer -CommandName git -InputText 'git sta'
git               Active                  11.50       3
```

One record per `git` target (the set registers one) and none for `git.exe`; `Get-Completer` does list a separate `git.exe` target, which `-CommandName git` did not select, as section 2.1 says (names are literal). The Pending target was loaded and called (`LoadMilliseconds` set, `ElapsedMilliseconds` the call alone), and was Active on the second call. Result: **pass**.

## Row 3: check 2, owner form

`<scratch>\check2-rustup.ps1`: the roadmap's `rustup` line, then the checks of check 2.

```text
rustup first application: C:\Users\Trent\.cargo\bin\rustup.exe
> Register-Completer -CommandName rustup -FromGenerator 'rustup completions powershell' -PassThru -Verbose
VERBOSE: Resolved 'rustup' to the application 'C:\Users\Trent\.cargo\bin\rustup.exe'.
VERBOSE: Performing the operation "Register completers from the output of 'C:\Users\Trent\.cargo\bin\rustup.exe completions powershell'" on target "rustup".
VERBOSE: Ran 'C:\Users\Trent\.cargo\bin\rustup.exe completions powershell': exit 0, 48173 bytes, 42 ms.
VERBOSE: Captured 1 registrations from the output of 'rustup completions powershell': 'rustup'.
VERBOSE: Registered 'rustup' from the generator 'rustup completions powershell'.
records: 1
type: CompleterActions.CompleterRegistration
State=Active Source=Managed IsManaged=True Trusted=True IsNative=True
ScriptPath='' (empty: True)
Generator='rustup completions powershell' equals string: True
ImportModule: CompleterActions.ScriptImport.5d3f36b10b884eb0967683c493301981 (not null: True; not CompleterActions: True)
ScriptBlock bound to: CompleterActions.ScriptImport.5d3f36b10b884eb0967683c493301981; ScriptText length: 47999
> Get-Completer -CommandName rustup -Native -State Active
rustup rustup  Active Managed True rustup completions powershell
> Test-CompleterRegistration -CommandName rustup -Native -InputText 'rustup to' -TargetOnly
toolchain      toolchain    ParameterValue True       Install, uninstall, or list toolchains
> Measure-Completer -CommandName rustup
rustup            Active                   2.49      26
> Unregister-Completer -CommandName rustup -Native
after Unregister-Completer, Get-Completer -CommandName rustup -Native: 0
```

One record: Active, Managed, `Trusted` `$true`, empty `ScriptPath`, `Generator` equal to the string; the verbose lines are those of sections 3.2 and 3.9 in order; `Unregister-Completer` removed it. Result: **pass**.

## Row 4: check 29, the installed generators

`<scratch>\run29.ps1` runs `<scratch>\check29.ps1` in one fresh `pwsh -NoProfile -File` child per tool, from the empty folder `<scratch>\cwd` (so `just` completes the recipes of whatever `justfile` it finds above that folder; the count depends on the directory, as appendix A says). Each child ran `Register-Completer -CommandName <tool> -FromGenerator '<generator>' -PassThru -Verbose`, then `Test-CompleterRegistration -CommandName <tool> -Native -InputText '<line>' -TargetOnly`, took snapshots before and after of `Get-PSReadLineKeyHandler -Bound -Unbound` (196 entries), `Get-PSReadLineOption | Format-List *`, the global function and alias tables, and the module's own function list, then `Measure-Completer` and `Unregister-Completer`. In all 13: one record, Active, Managed, Trusted, `Generator` equal to the string; key handlers, PSReadLine options, global functions, global aliases, and the CompleterActions function list unchanged (0 added, 0 removed); `JUST_COMPLETE` empty before and after; the registration removed afterwards.

| Tool | Generator | Line | Matches from the target | Ran (bytes, ms) | Register wall time (ms) |
| --- | --- | --- | --- | --- | --- |
| gh | `gh completion -s powershell` | `gh pr ` | 18 (checkout, checks, close ...) | 10708, 64 | 299.7 |
| kubectl | `kubectl completion powershell` | `kubectl ` | 45 | 11436, 113 | 358.1 |
| docker | `docker completion powershell` | `docker ` | 72 | 10820, 88 | 324.2 |
| rustup | `rustup completions powershell` | `rustup ` | 26 | 48173, 73 | 312.2 |
| uv | `uv generate-shell-completion powershell` | `uv pip ` | 46 | 761898, 76 | 567.8 |
| uvx | `uvx --generate-shell-completion powershell` | `uvx ` | 104 | 19321, 111 | 396.2 |
| rg | `rg --generate complete-powershell` | `rg ` | 187 | 26020, 179 | 547.0 |
| fd | `fd --gen-completions powershell` | `fd ` | 81 | 13808, 209 | 622.4 |
| ruff | `ruff generate-shell-completion powershell` | `ruff ` | 24 | 46198, 84 | 350.2 |
| just | `just --completions powershell` | `just ` | 82 (recipes of the justfile found above `<scratch>\cwd`) | 103, 67 | 327.7 |
| aimem | `aimem --show-completion powershell` | `aimem ` | 28 | 810, 776 | 1018.1 |
| dotnet | `dotnet completions script pwsh` | `dotnet ` | 33 | 175251, 187 | 511.9 |
| codex | `codex completion powershell` | `codex ` | 69 | 281689, 145 | 509.6 |

All 13 returned at least one match from the target, and twelve counts equal appendix A's run 3 exactly (`gh` 18, `kubectl` 45, `docker` 72, `rustup` 26, `uv` 46, `uvx` 104, `rg` 187, `fd` 81, `ruff` 24, `aimem` 28, `dotnet` 33, `codex` 69; `just` differs by directory only, 82 against 85). The `aimem` (typer) child wrote two warnings and left the key handlers alone:

```text
WARNING: The script the generator 'aimem --show-completion powershell' printed called Import-Module, which CompleterActions did not run: a generated script may not change PSReadLine, import modules, or define global aliases.
WARNING: The script the generator 'aimem --show-completion powershell' printed called Set-PSReadLineKeyHandler, which CompleterActions did not run: a generated script may not change PSReadLine, import modules, or define global aliases.
```

The first application for each name was a console `.exe` (for example `C:\Program Files\GitHub CLI\gh.exe`, `C:\Program Files\Docker\Docker\resources\bin\docker.exe`, `C:\Users\Trent\.pi\agent\bin\rg.exe`), so none met the `.cmd` rule. Result: **pass** for all 13.

The `gh` form of the roadmap's third line, `Test-CompleterRegistration -CommandName gh -Native -InputText 'gh pr ' -TargetOnly`, is the `gh` row above: 18 subcommands from `gh` (`checkout`, `checks`, `close`, `comment`, `create`, `diff` first), not file names.

## Row 5: check 29, the refusals

`<scratch>\check29-refuse.ps1`, one child per call, from `<scratch>\cwd`, each with `Register-Completer -CommandName <tool> -FromGenerator '<generator>' -PassThru -ErrorAction Stop`:

```text
first application for 'pip': C:\Users\Trent\AppData\Local\Programs\Python\Python314\Scripts\pip.exe
> Register-Completer -CommandName pip -FromGenerator 'pip completion --powershell' -PassThru
terminating: System.Management.Automation.RuntimeException
message: Failed to register completers from the generator 'pip completion --powershell'. The output of the generator defines the function 'TabExpansion', which would replace PowerShell's completion entry point.
registered afterwards for 'pip': 0
TabExpansion function present afterwards: False
key handlers unchanged: True
global functions added: 0

first application for 'gh': C:\Program Files\GitHub CLI\gh.exe
> Register-Completer -CommandName gh -FromGenerator 'gh completion -s bash' -PassThru
message: Failed to register completers from the generator 'gh completion -s bash'. The output of the generator is not a PowerShell script: 189 parse errors, the first at line 3, column 12: An expression was expected after '('.
registered afterwards for 'gh': 0
TabExpansion function present afterwards: False
key handlers unchanged: True
global functions added: 0
```

Both texts are section 3.3's, with the 189 parse errors appendix A states. The first run of this harness reported 22 added global functions; they were `posh-git`'s functions, autoloaded by the harness's own `Get-Command TabExpansion` probe, not by the module (the probe was changed to `Test-Path Function:\TabExpansion` and the two calls re-run, giving the output above). Result: **pass**.

## Row 6: check 22, trusted fixtures against the 3.1.0 build

`<scratch>\import-fixtures.ps1`, once per build in two processes, over the 17 fixtures in `<repo>\tests\Fixtures\ImportCompleterScript` (the same files for both builds), each imported with `Import-CompleterScript -LiteralPath <file> -Trusted` and, as a control, without `-Trusted`. For each call it dumps every property of every record except `ScriptBlock`, `ImportModule` and `Generator` (the last does not exist in 3.1.0), or the error message; `<scratch>\compare-fixtures.ps1` compares the two dumps.

```text
fixtures: 17; entries: 34
identical: 31; different: 3; keys only in branch: 0
DIFF  CobraShapeCompleter.ps1 [Trusted]
   3.1.0 : records 0; error: ... Cannot process command because of one or more missing mandatory parameters: ParameterName.
   branch: records 1 (Key=cobrafixture; IsNative=True; Native=True; Source=Imported; Trusted=True; ...)
DIFF  EveryCommandParameterCompleter.ps1 [Trusted]
   3.1.0 : records 0; error: ... Cannot process command because of one or more missing mandatory parameters: CommandName.
   branch: records 0; error: ... The script registers a completer for the parameter 'EveryCommandFixtureName' of every command, which CompleterActions does not manage. Name the command with -CommandName.
DIFF  NativeFallbackCompleter.ps1 [Trusted]
   3.1.0 : records 0; error: ... A parameter cannot be found that matches parameter name 'NativeFallback'.
   branch: records 0; error: ... The script registers a native fallback completer, which CompleterActions does not manage.
```

All 15 other trusted fixtures, `ParameterNameArrayCompleter.ps1` included (2 records, identical), give the same records or the same error as 3.1.0, and every strict call gives the same result as 3.1.0, including the cobra fixture's grammar refusal. The three differences are the two sanctioned changes of section 1 and section 5 (the cobra form imports; `-ParameterName` without `-CommandName` and `-NativeFallback` fail with the text that names the form). Result: **pass**.

## Row 7: check 22, the cobra fixture completes as the pasted script does

`<scratch>\check22-cobra.ps1`, in two processes. The first imports `CobraShapeCompleter.ps1` under `-Trusted`, pipes the record to `Register-Completer`, and completes `cobrafixture b`; the second dot-sources the same file and calls `TabExpansion2`:

```text
records: 1; Key=cobrafixture IsNative=True Trusted=True Source=Imported
Test-CompleterRegistration -CommandName cobrafixture -Native -InputText 'cobrafixture b' -TargetOnly:
  beta` gamma | beta gamma
  beta-two | beta-two
pasted script, TabExpansion2 on 'cobrafixture b':
  beta` gamma | beta gamma
  beta-two | beta-two
```

Without `-Trusted` the import fails with the grammar's findings, the third being `The script does not identify whether the completer is native or parameter-based. Add -Native for a native command completer or -ParameterName for a command parameter completer.`, as in 3.1.0. With scripts saved to files:

```text
p  : Failed to import completer script. Failed to execute completer script '<scratch>\tmp22\p.ps1' in the import scope. The script registers a completer for the parameter 'p' of every command, which CompleterActions does not manage. Name the command with -CommandName.
nf : Failed to import completer script. Failed to execute completer script '<scratch>\tmp22\nf.ps1' in the import scope. The script registers a native fallback completer, which CompleterActions does not manage.
```

Result: **pass**.

## Row 8: check 27, surface

`<scratch>\surface.ps1`, once per build in two processes, then `<scratch>\compare-surface.ps1` over the two JSON files. For each exported function the dump holds the default set, the `OutputType` names, the parameter names, and for each parameter set its name, `IsDefault`, and each parameter's type, `Mandatory`, `Position`, `ValueFromPipeline`, `ValueFromPipelineByPropertyName`, and aliases. For each exported type of the `CompleterActions` namespace it holds the kind and the property list in declaration order (enum names and values for an enum).

```text
branch: functions 13 (Export-CompleterSet, Get-Completer, Import-CompleterScript, Import-CompleterSet, Measure-Completer, New-CompleterScript, Register-Completer, Reset-Completer, Test-CompleterRegistration, Test-CompleterScript, Test-CompleterSet, Unregister-Completer, Update-CompleterSet); aliases 0; cmdlets 0
3.1.0 : the same without Measure-Completer (12); aliases 0
assembly: CompleterActions.Core 3.0.0.0 on both builds
functions only in branch: Measure-Completer
command differences: 2
  Register-Completer : parameter added -FromGenerator
  Register-Completer [Generator] : set added (4 parameters)
types: 3.1.0 6; branch 7
  CompleterActions.CompleterMeasurement : type added (sealed class, 15 members)
  CompleterActions.CompleterRegistration (sealed class -> sealed class): 18 -> 19 members
      => Generator:System.String
      3.1.0 prefix kept in order: True
  CompleterScriptFinding (7), CompleterState (6), CompleterType (2), CompletionMatch (13), ImportedCompleterRegistration (16): identical
other exported types: the same five CompleterActions.Internal types on both builds
```

`CompleterMeasurement`'s properties, in order, are `Key`, `RuntimeKey`, `CommandName`, `ParameterName`, `IsNative`, `CompleterType`, `State`, `InputText`, `CursorPosition`, `WordToComplete`, `LoadMilliseconds` (`double?`), `ElapsedMilliseconds` (`double?`), `ResultCount` (`int?`), `ErrorCount`, `Error`, which is section 2.5's table. `Measure-Completer` has the sets `Command` (default), `CommandParameter`, `InputObject`, and `Native`, and `OutputType` `CompleterActions.CompleterMeasurement`. No parameter, set, default set, or output type of the 12 functions of 3.1.0 changed or went away, except `Register-Completer`'s added `Generator` set; the namespace's types and property lists equal 3.1.0's except `CompleterMeasurement` and `Generator`; the assembly version is 3.0.0.0. The check's version line (`3.2.0`, and `preview1` on the preview commit) belongs to the release commits and is not part of this row; the branch still reports 3.1.0. Result: **pass**.

## Row 9: check 30, the PS_Completers suite

`<scratch>\check30-suite.ps1`: it puts `<repo>\build` first on `$env:PSModulePath`, asserts that the first `CompleterActions` that `Get-Module -ListAvailable` finds is `$module`, that `Import-Module -Name CompleterActions -MinimumVersion 3.0.0` resolves to it, then runs the clone's suite from the clone root with `Invoke-Pester -Path ./tests -CI`:

```text
PSModulePath[0]: C:\Users\Trent\AppData\Local\Temp\m32\INT\CompleterActions\build
first CompleterActions on PSModulePath: <repo>\build\CompleterActions (ModuleVersion 3.1.0)
ModuleBase first: <repo>\build\CompleterActions
Pester: 6.3.0
Running tests from 7 files.
[+] ...\tests\Choco.Tests.ps1 1.75s (15 tests)
[+] ...\tests\Completers.Tests.ps1 14.42s (181 tests)
[+] ...\tests\PathQuoting.Tests.ps1 43.53s (143 tests)
[+] ...\tests\Review.EndOfOptions.Tests.ps1 20.9s (86 tests)
[+] ...\tests\Review.LiteralInsertion.Tests.ps1 6.22s (170 tests)
[+] ...\tests\Review.SecretsAndTargets.Tests.ps1 3.07s (81 tests)
[+] ...\tests\Review.TabTimeActions.Tests.ps1 25.65s (159 tests)
Tests completed in 115.57s
Tests Passed: 835, Failed: 0, Skipped: 0, Inconclusive: 0, NotRun: 0
```

Result: **pass**.

## Row 10: check 30, strict import of every PS_Completers script

`<scratch>\check30-scan.ps1`, once per build in two processes, over every `*_completer.ps1` in the clone: `Test-CompleterScript -LiteralPath <all 176>`, then `Import-CompleterScript -LiteralPath <script>` (strict, no `-Trusted`), one call per script, and a CSV of each record's script, `CommandName`, `ParameterName`, and `IsNative`:

```text
branch: scripts: 176; Test-CompleterScript findings: 0
        strict Import-CompleterScript: 176 of 176 scripts imported, 372 records, 0 failures; scripts with at least one record: 176
        records CSV SHA256: D2148C0C4CA8BE9ABC4A7A708558047BFF2E50904A4644981DE40FD301DA5B11 (372 lines)
3.1.0 : scripts: 176; Test-CompleterScript findings: 0
        strict Import-CompleterScript: 176 of 176 scripts imported, 372 records, 0 failures; scripts with at least one record: 176
        records CSV SHA256: D2148C0C4CA8BE9ABC4A7A708558047BFF2E50904A4644981DE40FD301DA5B11 (372 lines)
```

The two record files are byte-identical. Result: **pass**.

## Row 11: the full suite with the Store `pwsh` alias first on `PATH`

The suite run of row 1 is this check; no change was made to `PATH`, on which the zero-byte Store alias is first. `<scratch>\path-alias.ps1` (no module import, so no preamble) shows it in a `-NoProfile` child:

```text
PSHOME: C:\Program Files\WindowsApps\Microsoft.PowerShell_7.7.0.0_x64__8wekyb3d8bbwe
Get-Command pwsh -CommandType Application -All, in order:
  C:\Users\Trent\AppData\Local\Microsoft\WindowsApps\Microsoft.PowerShell_8wekyb3d8bbwe\pwsh.exe  (Length 0; Attributes Archive, ReparsePoint)
  C:\Program Files\WindowsApps\Microsoft.PowerShell_7.7.0.0_x64__8wekyb3d8bbwe\pwsh.exe  (Length 212760; Attributes Archive)
  C:\Users\Trent\AppData\Local\Programs\pwsh7\pwsh.exe  (Length 212760; Attributes Archive)
  C:\Users\Trent\AppData\Local\Microsoft\WindowsApps\pwsh.exe  (Length 0; Attributes Archive, ReparsePoint)
first is under WindowsApps and a reparse point with length 0: True
```

The suite passed (1476 passed, 0 failed, 17 skipped), so no test resolved `pwsh` through the alias. Result: **pass**.

## Row 12: section 8, the native fallback on 7.7.0

`<scratch>\s8-reach.ps1`: the engine's `Register-ArgumentCompleter` syntax on 7.7.0 has the `-NativeFallback` set. After `Register-ArgumentCompleter -NativeFallback -ScriptBlock { 'fb' }`, `Get-Completer` lists a Discovered native record keyed `___ps::<native_fallback_key>@@___`, and `Measure-Completer -InputObject <that record>` writes one error and no record:

```text
ERROR [CompleterMeasureFailed,Measure-Completer/InvalidOperation]: Failed to measure the completer '___ps::<native_fallback_key>@@___'. The target is PowerShell's native fallback completer, which Measure-Completer does not measure.
```

This is the spec's 7.6-and-later row, shown on 7.7.0 only. Result: **pass**.

## Row 13: section 8, `Stopwatch` resolution

`[System.Diagnostics.Stopwatch]::IsHighResolution` is `True` with `Frequency` 10000000 on this Windows machine. The Ubuntu leg of CI is the spec's check for Linux; it is not covered here. Result: **pass** (reported).

## Rows 14 to 17: not run

| Row | Item | Status and reason |
| --- | --- | --- |
| 14 | An installed 7.4, 7.5, or 7.6 `pwsh` | not run: the only engine installed is 7.7.0 (the Store package, and a second copy under `C:\Users\Trent\AppData\Local\Programs\pwsh7`, also 7.7.0); `C:\Program Files\PowerShell` holds only `Scripts`. Nothing was installed for this check. CI runs 7.4, 7.5, 7.6, and preview. |
| 15 | The owner's WSL | not run: the distributions are Ubuntu (`kubectl`, `docker`, `dotnet` present), kali-linux, and docker-desktop, and `pwsh` is not installed in Ubuntu or kali-linux (`bash: pwsh: command not found`); `gh`, `rustup`, `uv`, `just`, `rg`, `fd`, `ruff`, and `codex` are not installed in them either. Nothing was installed. |
| 16 | A measured completer calling `Read-Host`, and Ctrl+C | not run, owner: needs an interactive host. |
| 17 | Constrained language mode | not run, owner: a manual run in a constrained session. |

## Notes for the orchestrator

1. **`just` count.** The `just` completer's match count depends on the `justfile` `just` finds above the working directory (82 here against appendix A's 85 and the review's 92); the row's check, at least one match from the target, holds.
2. **Version.** The branch build reports `ModuleVersion` 3.1.0, as section 9 says until the release commit; check 27's `3.2.0` line is therefore for the preview commit.
3. **Pester 6.3.0 locally.** The machine has Pester 6.3.0; row 1 and row 9 ran under it.
