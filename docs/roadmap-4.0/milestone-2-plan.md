# Milestone 2 plan: diagnostics and native generators (3.2.0)

Drafted: 2026-12-05, synced on 2026-12-06 to the spec as revised after its independent review
Base: main at `66a71e0` (3.1.0 stable, release commit `4079460`, tag v3.1.0)
Spec: `docs/roadmap-4.0/milestone-2-spec.md` (accepted 2026-12-06). Section numbers below (s2.3) point into it; check numbers (check 18) are its section 12.
Roadmap: `docs/roadmap-4.0.md`, milestone 2, decisions 2, 3, and 5 (locked). Ships first as `v3.2.0-preview1`, then as `v3.2.0` from the same code once the preview has soaked (s9).
Docs base: the commit on main that carries this plan, the accepted spec, and the owner's roadmap edits (s10, question 23). It reaches main through a docs-only pull request, which starts no CI. The feature branch is cut from it, and the documents gate compares with it.

The plan implements s1 to s12 as the spec is written, which is to the recommended answer of every one of the 23 questions of s13. The owner answered all 23 as recommended on 2026-12-06; "Owner decisions" lists each with the package it binds.

The spec says what the module does. This plan says how the work is split, in what order, which files each package touches, and how each package is accepted. Where the spec leaves an internal choice open, the plan picks one under "Internal design choices".

## Current-state facts the plan builds on

Read on 2026-12-05 in the worktree at `66a71e0`, or run where marked, with `pwsh -NoProfile` 7.7.0 on Windows 11.

- **Manifest and build.** `CompleterActions.psd1`: 12 functions at lines 75 to 88, `ModuleVersion = '3.1.0'` (15), `# Prerelease = ''` (129). `CompleterActions.build.ps1`: `FunctionsToExport` from `src/Public` (89, 320); `compile` (55 to 80) builds the core with `FileVersion` and `InformationalVersion` from the manifest and copies the dll to `lib/` and `build/CompleterActions/lib`; `external_help` throws when a set's markdown syntax and PARAMETERS disagree (447); `release_check` passes with a warning when HEAD has no tag (493).
- **Core.** `src/Core/CompleterActions.Core.csproj`: `net8.0`, `Nullable`, `TreatWarningsAsErrors`, `GenerateDocumentationFile`, `AssemblyVersion` 3.0.0.0 (line 10), `System.Management.Automation` 7.4.0 (20). `Types/CompleterRegistration.cs` is sealed, strings default to and store empty, 18 properties ending `ImportModule`, `ScriptBlock`, `ScriptText` (87 to 95). `CompletionMatch.cs` has the same pattern and is built with a typed hashtable cast (`src/Private/New-CompletionMatch.ps1` line 63).
- **Record builders.** `src/Private/New-CompleterRegistrationRecord.ps1` (59 to 122) builds every record and already takes `-ImportModule`; `Copy-CompleterRegistration.ps1` lines 39 to 57 copy each property by hand. Of the twelve `New-CompleterRegistrationRecord` calls in `src`, only `src/Public/Get-Completer.ps1` line 208 (the Stale record) rebuilds a managed record that could be a generator's; the others build Discovered, Pending, or Failed records, or a new record.
- **Format.** `CompleterActions.Format.ps1xml`: `CompleterRegistrationTable` (line 5, seven columns), `CompleterScriptFindingList` (64), `CompletionMatchTable` (99).
- **Register-Completer.** Sets at `src/Public/Register-Completer.ps1` lines 204 to 256 (`CommandParameter` default). The lazy form's explicit-target check is lines 335 to 342. The plain sets build their records with `Trusted = $false` (382 to 388). Each target is resolved, confirmed, and written on its own (394 to 415).
- **Conflicts and writes.** `Resolve-CompleterRegistrationConflict` already resolves a batch in order (loop from line 130); its texts are at 197 and 203; an eager record is existing only for the same block, or the same text, `ScriptPath`, tier, file, and context (177 to 192). `Add-CompleterRegistration` writes a batch as one transaction with rollback (87 to 162), as `Import-CompleterSet.ps1` line 353 uses it.
- **Capture.** `src/Private/Import-CompleterScriptDefinition.ps1` takes an `ExternalScriptInfo` (line 39); `New-Module` named `CompleterActions.ScriptImport.<guid>`, `-Function @()` (50); a recorder whose two sets require `-Native` or `-ParameterName`, with `[string[]] $ParameterName` (58 to 78); `NewBoundScriptBlock` (85); dot-source (98); texts at 107 and 119. `Import-CompleterScript.ps1` calls it for both tiers (155) after the strict grammar (149 to 153) and records each block in `$script:CompleterImportedScriptBlocks` (163). `tests/CompleterImporter.Tests.ps1` line 548 pins the trusted import of `-ParameterName @('Name', 'Path')` as two targets.
- **Lazy stub.** `src/Private/Invoke-CompleterLazyStub.ps1`: Active delegates (85 to 88); Pending imports and swaps every Pending sibling of the same script and tier (103 to 152); a failure stores `Failed` with `LoadError` unless the script replaced its own record (160 to 189); the real block is called last (193). No seam between load and call.
- **Neighbouring commands.** `Test-CompleterRegistration.ps1`: cursor text (153), output taken with `.Invoke($args)` (233), `TabExpansion2` (250). `Reset-Completer.ps1`: sets 90 to 112, `Write-CompleterResetError` 120 to 136, the input-object error (153), script-block reason 225. `Export-CompleterSet.ps1`: own selection 189, piped in-memory text 246. `Get-Completer.ps1`: sets without `ValueFromPipelineByPropertyName` (113 to 128); a Stale or Failed record and its Conflicted twin both returned (202 to 214).
- **Help probe.** `Invoke-CompleterHelpProcess.ps1`: cap 1048576 (66), temp directory and `NO_COLOR` (76, 77), stdin closed (114), excess dropped with no flag (176 to 180), result fields (244 to 253). Timeout `$script:CompleterHelpProbeTimeoutSeconds = 5` (`Bootstrap.ps1` line 6). `Resolve-CompleterHelpProbeApplication.ps1`: escaped `Get-Command -CommandType Application` (51); the bare reasons are locals (76 to 126) that reach the caller only inside the probe's `Warning` sentence, with its `-HelpText` advice (58, 131).
- **Faking a program.** `tests/CompleterHelpProbe.Tests.ps1`: `$script:PwshPath` from `$PSHOME` (line 4); `Install-TestRunnerShim -Fake` (654 to 702); `New-TestProcessResult` (755 to 778); `Write-TestByteFixture` (783 to 817).
- **Tests that pin the surface.**
  - `tests/CompleterActions.Tests.ps1`: parameters 3.1.0 adds (348 to 376); all twelve commands' help (378, count at 388); "binds every piped object to the InputObject set" (It at 923: no `ValueFromPipelineByPropertyName` on `CommandName`, `ParameterName`, `Native`; only `Get-Completer` listed); bare-key cases (936 to 945, `Should -Throw`); the export test (1812 to 1836, count at 1833); the parameter-help (2069) and syntax (2166) tests cover every packaged command.
  - `tests/CompleterClasses.Tests.ps1`: property lists (It at 13, `CompleterRegistration` at 16 to 20); string defaults (47 to 68); registration view header (125); output types (132 to 147, 12 cases); assembly 3.0.0.0 (149 to 179).
  - `tests/CompleterRegistration.Tests.ps1`: manifest list equals `src/Public` (15 to 28); one help page per function (1069).
- **Docs.** The help XML is generated by `external_help`. `CHANGELOG.md` `## [Unreleased]` (line 8) is empty; link block at 1306 and 1307. `.github/copilot-instructions.md` lines 6 and 8 say twelve. `README.md` command table ends at 49, the `src\Public` list at 401. `about_Import_Completers`: `THE TRUSTED TIER` (78), `CHOOSING A TIER` (111), `VERIFYING REGISTRATIONS WITH TEST-COMPLETERREGISTRATION` (1002); `about_Completer_Sets`: `THE PSREADLINE NEUTRALITY PROMISE` (393 to 401).
- **Suite and CI.** 652 `It` blocks in 14 files (static count); the last full local run at 3.1.0 was 1152 passed, 0 failed, 16 skipped. `.github/workflows/ci.yml`: eight legs (Windows and Ubuntu by 7.4, 7.5, 7.6, preview), `paths-ignore` `docs/**` and `CHANGELOG.md` (lines 7 to 16). `release.yml` runs on `v*` tags with its own Pester run. Benchmark tool: `tools/Measure-CompleterStartup.ps1`.
- **The measured call (plan probe, 7.7.0 Windows only).** With `$ErrorActionPreference = 'Stop'` at the caller's script scope, a module function called a completer bound to the global session state, and one bound to another module, through `$sb.InvokeWithContext($null, $variables, $args)` (`$variables` defining `ErrorActionPreference = 'Continue'`) inside `. { $output = ... } 2>&1 | ForEach-Object { $errors.Add($_) }`. `Write-Error 'x'; 'after'` gave one output and one captured error; `throw 'boom'` was caught as `boom`; `'aa', [CompletionResult]::new('cc'), 5, $null` gave 3 non-null items; `,@('n1', 'n2')` gave 1; `Write-Host` reached the host. Spec run 6 adds the global-`Stop` case with the same result. Script: `%LOCALAPPDATA%\Temp\m32\research\plan\call.ps1`.
- **Alias proxies (plan probe, 7.7.0 Windows only).** In a `New-Module` capture whose `Set-Alias` function forwards to `Microsoft.PowerShell.Utility\Set-Alias`, text dot-sourced at the module's top level: no scope forwarded as `-Scope 1` put the alias in the module's script scope; `-Scope 1` forwarded as `2` put it in the global scope, as the cmdlet called from the text does (s3.10). `Set-Alias -Scope Private` is accepted by the cmdlet. Script: `...\m32\plan\alias.ps1`.

## Internal design choices

1. **`Generator` is one appended property and one builder parameter.** `CompleterRegistration.Generator` (string, empty by default) after `ScriptText`, with a doc comment. `New-CompleterRegistrationRecord` gains `-Generator [string]`; `Copy-CompleterRegistration` copies it; `Get-Completer.ps1` line 208 passes it. No other builder changes (facts). `ImportedCompleterRegistration` is untouched, so `Register-Completer -InputObject` keeps giving an empty `Generator` and `Trusted` `$false` (s4) with no code change.
2. **`CompleterMeasurement` is one sealed class with nullable numbers.** `src/Core/Types/CompleterMeasurement.cs`, properties in s2.5 order, strings in the house pattern, `double? LoadMilliseconds`, `double? ElapsedMilliseconds`, `int? ResultCount`, `int ErrorCount`. `Measure-Completer` builds it with a typed hashtable cast, as `New-CompletionMatch.ps1` line 63 does. The view `CompleterMeasurementTable` uses script-block columns that print `ToString('0.00')` and nothing for `$null`.
3. **The line is derived by one private function.** `ConvertTo-CompleterInvocation -InputText -CursorPosition` implements s2.2 rules 1 to 7 (command, element, word by kind, array item, attached argument, unclosed quote, fake bound parameters from `StaticParameterBinder` and `SafeGetValue`) and returns `CommandAst`, `CommandElementValue`, `Element` (null when none), `WordToComplete`, `CursorPosition`, and `FakeBoundParameters`, or throws one of s2.2's four line texts. `-CursorPosition` without `-InputText`, a position past the end, and a bad `-InputText` are all refused in `begin`, before any target. Default lines are cached by text for the call. The per-target tests of s2.2 (the line runs the target, an alias of a native command does not, a cursor on a parameter token for a parameter target) are inline in `Measure-Completer`, before any load. Starting point: `%LOCALAPPDATA%\Temp\m32\research\spec\derive.ps1`.
4. **The call goes through one private function.** `Invoke-CompleterMeasuredCall -ScriptBlock -ArgumentList` does what the probe in the facts did: `InvokeWithContext` defining `$ErrorActionPreference = 'Continue'` in the block's own scope (set in `Measure-Completer`'s scope it would not reach a block bound to the global session state), errors collected by `2>&1` on a dot-sourced inner block, a `Stopwatch` around the call only. It returns `ElapsedMilliseconds`, `Output` (not unrolled), `Errors`, and `TerminatingError` (the base exception's message). It does not touch `$Error`.
5. **Pending loads through a `-LoadOnly` switch on the stub.** `Invoke-CompleterLazyStub -LoadOnly` returns after the load instead of calling the real block (line 193). `Measure-Completer` times that call, then reads the state again: Active from this load means the live entry is called through choice 4; Failed means the new `LoadError` is reported; anything else gives s2.4's did-not-activate text. Without the switch the prompt path is unchanged.
6. **Targets and states come from the commands that already resolve them.** `Native`, `CommandParameter`, and `InputObject` resolve as `Reset-Completer` does, without `ValueFromPipelineByPropertyName` (s2.1), and skip a repeated identity with a `begin`-block set (`Reset-Completer.ps1` line 116). The `Command` set (position 0 there only) calls `Get-Completer` once per `process` call and keeps its records whose `CommandName -eq` the name, in its order. The state is read with `Resolve-CompleterRegistrationState -Target` just before each target: a Stale or Failed managed state with a runtime entry is measured as Conflicted through the live entry (s2.4). The native fallback target is recognised by its `RuntimeKey` `___ps::<native_fallback_key>@@___`, compared ordinally, the key s2.4 records from 7.7.0. Each record is written with `$PSCmdlet.WriteObject` as soon as it is built.
7. **One capture function, two inputs.** `Import-CompleterScriptDefinition` keeps its `Script` set (`-LiteralPath -Script`) and gains a `Text` set (`-Text -Generator`). Both build the same module, named as today, with one recorder:
   - The recorder declares s3.4's three sets, `-ParameterName [string[]]`, and records `Kind`: `Native`, `Parameter`, `EveryCommandParameter`, or `NativeFallback`, plus today's fields, so `IsNative` stays what `Import-CompleterScript` reads.
   - The `Script` set, after capture, throws on the first `EveryCommandParameter` or `NativeFallback` with s5's text inside the existing wrapper. It adds no neutralising function, no `Stop`, and no clean-up (s5). `Import-CompleterScript.ps1` is not edited.
   - The `Text` set first snapshots the process environment (`[Environment]::GetEnvironmentVariables()`), then defines inside the module only: no-op functions for `Set-PSReadLineKeyHandler`, `Remove-PSReadLineKeyHandler`, `Set-PSReadLineOption`, and `Import-Module` that take any arguments and record their name; `Set-Alias` and `New-Alias` proxies that record and do nothing for `-Scope Global`, and otherwise call the `Microsoft.PowerShell.Utility` cmdlet with the scope moved one level out, because the proxy is itself a scope: no scope and `Local` become `1`, a number `n` becomes `n + 1`, `Script` stays, `Private` becomes `1` with `-Option Private` added (facts, alias probe; `Private` not probed). It sets `$ErrorActionPreference = 'Stop'` and dot-sources `[scriptblock]::Create($Text)`.
   - When the text has run, the `Text` set reads the definitions and the neutralised names, then removes from the module the `Stop` preference, the recorder, the six functions, and its own variables (`Remove-Item Function:\...`, `Remove-Variable`), so what remains is what the text defined (s3.4). On a failure it restores the environment snapshot (set every saved variable, remove every added one) before it throws s3.4's text (s3.7).
   - It returns `Definitions`, `Module`, and `Neutralized` (distinct names, first-call order). Starting point: `%LOCALAPPDATA%\Temp\m32\research\spec\cap.ps1`.
8. **The generator runner sits beside the help probe and reuses it.** Three new private functions:
   - `ConvertTo-CompleterGeneratorCommand -Generator` splits the string by s3.1, including numbers, `--flag="a b"`, a leading `&`, and the refusals of an empty string, a trailing `&`, and `--%`. Starting point: `...\m32\spec\split.ps1`.
   - `Invoke-CompleterGenerator -Application -Arguments` runs `Invoke-CompleterHelpProcess` with `$script:CompleterHelpProbeTimeoutSeconds`, applies s3.2's failure table, decodes with `ConvertFrom-CompleterHelpOutput`, and returns `Text`, `ExitCode`, `Bytes`, `ElapsedMilliseconds`, and the standard error excerpt (three non-blank lines, ` / `, 500 characters).
   - `Assert-CompleterGeneratorScript -Text` runs s3.3's four checks on one parse.
   - Two shared helpers gain one field each: `Invoke-CompleterHelpProcess` returns `StandardOutputTruncated`, and `Resolve-CompleterHelpProbeApplication` returns `Reason` (the bare reason, without the `-HelpText` advice). The probe ignores both (gate: `CompleterHelpProbe.Tests.ps1` and `CompleterScaffold.Tests.ps1` pass unchanged).
9. **All or none is one conflict pass and one write.** The `Generator` branch of `Register-Completer` builds every selected record (names deduplicated by identity, each with the spelling `-CommandName` gives, `-ImportModule` the capture module, `-Generator` the string), calls `Resolve-CompleterRegistrationConflict` once with the batch, throws the first `Problem` under s3's prefix, and calls `Add-CompleterRegistration` once with the batch. One `ShouldProcess` before the generator runs (s3.8). The other sets keep their per-target loop (question 8).
10. **"The same generator again" is one rule in the conflict function.** In `Resolve-CompleterRegistrationConflict`, after the Stale and Failed checks, a record with a non-empty `Generator` is existing when the managed record's `Generator` and `ScriptText` both equal it ordinally (question 13). Nothing else changes, so a generator record meets every other form as a managed record that is not theirs (s4).
11. **Reset and Export each gain one branch.** `Reset-Completer` checks a non-empty `Generator` just before line 223's branch; its text lists every managed target with the same `Generator` (from `Get-ManagedCompleterRegistrationTable`), joined with `, `, and doubles each single quote of the string. `Export-CompleterSet` warns for each generator record its own selection leaves out (line 189) and checks `Generator` before the in-memory text for piped input (line 246).
12. **Two new test files and two fixture folders.** `tests/CompleterMeasure.Tests.ps1`, `tests/CompleterGenerator.Tests.ps1`, `tests/Fixtures/Measure/`, `tests/Fixtures/Generator/`. Generator fixtures are `pwsh` scripts run as `& '<pinned pwsh>' -NoProfile -File '<fixture>' ...`, with milestone 1's pinned path (`Join-Path $PSHOME 'pwsh.exe'` or `'pwsh'`), never the bare name. A fixture writes s12's marker (arguments, working directory, `NO_COLOR`, standard input). Byte-exact outputs are written into the test drive with `[System.IO.File]::WriteAllBytes`, as `Write-TestByteFixture` does. Validation records go in `docs/roadmap-4.0/validation/milestone-2-benchmark.md` and `milestone-2-runtime.md`.

## Work packages

### Rules for every package

Milestone 1's rules apply as written there (`milestone-1-plan.md`, "Rules for every package"), with these values:

- **Documents.** Implementers never edit `docs/roadmap-4.0.md`, `docs/roadmap-4.0/milestone-2-spec.md`, or this plan, and never restate a roadmap exit criterion. A spec or plan defect is reported, not fixed. Gate: `git diff <docs base> -- docs/roadmap-4.0.md docs/roadmap-4.0/milestone-2-spec.md docs/roadmap-4.0/milestone-2-plan.md` prints nothing.
- **Worktrees and merges.** One worktree and branch `m32/<wp>` per package, cut from the feature branch after its dependencies are merged. The build takes the module name from the folder leaf, so a worktree is reached through a junction named `CompleterActions`; `git -c core.longpaths=true worktree add`; a junction is removed without following it before any recursive delete. After every merge the orchestrator takes the feature branch's side of the generated files on conflict (`build`, `src/docs/CompleterActions/CompleterActions/CompleterActions-Help.xml`), rebuilds, and commits `chore(build): rebuild after merging <wp>`. A fresh worktree has no `lib/` until its first build.
- **Run steps,** three processes in order, no `pwsh` holding the repository build imported before step 1 (a loaded `CompleterActions.Core.dll` is locked): `pwsh -NoProfile -Command "Invoke-Build -Task build"`; the analyzer over `./src` and `./tests` with `./PSScriptAnalyzerSettings.psd1`, printing nothing; `pwsh -NoProfile -Command '$ErrorActionPreference="Stop"; Invoke-Pester -Path ./tests -CI'`. During work an implementer may run only the package's own test files after step 1.
- **Help with the parameter.** A package that adds a parameter, a parameter set, or a command adds its syntax block and parameter entries to the page under `src/docs/CompleterActions/` and its comment help in `src/Public/` in the same package; the build's syntax check (line 447) and the parameter-help test (2069) fail otherwise. WP6 writes the prose, examples beyond the first, and about topics.
- **C#.** Zero warnings; a doc comment on every public member; `AssemblyVersion` 3.0.0.0 and the 7.4.0 reference stay (decided for 3.x, s9).
- **Tests.** `-ErrorAction Continue` on every command whose error stream a test reads (CI runs Pester under `Stop`). No test runs a real installed generator or reads the real PS_Completers repository. No test hands the bare name `pwsh` to `-FromGenerator` or starts a child that does. Every platform skip uses the reason the spec's check gives, word for word, or the one this plan gives where the spec gives none.
- **Linux.** Each package passes locally on Windows; Linux is proven under WSL or by the first CI run on a draft pull request, and the review note says which.
- **Commits.** Conventional commits with a scope (`feat(measure):`, `feat(generator):`, `feat(capture):`, `feat(core):`, `test(...)`, `docs(help):`). Each message ends with exactly one trailer, `Co-Authored-By: <model name> <noreply@anthropic.com>`, naming the model that wrote the commit, and nothing else; no session line. Milestone 1's pre-PR check applies.
- **Files.** Commit `build/` text files and the regenerated help XML with their source; never `lib/`, `bin/`, `obj/`, or a dll. CR LF and UTF-8 without a BOM in every edited text file. Where a package says a file is unchanged, the gate is `git diff <feature base> -- <file>` printing nothing.

### WP1 Core types and the Generator property

Owns s2.5 (the type and view) and the `Generator` plumbing of s3.6. Day one.

Files: new `src/Core/Types/CompleterMeasurement.cs` (choice 2), `src/Core/Types/CompleterRegistration.cs` (choice 1), `CompleterActions.Format.ps1xml` (the measurement view), `src/Private/New-CompleterRegistrationRecord.ps1`, `src/Private/Copy-CompleterRegistration.ps1`, `src/Public/Get-Completer.ps1` (line 208 only), `tests/CompleterClasses.Tests.ps1`.

Tests: property lists (`Generator` last; a `CompleterMeasurement` case); string defaults for `CompleterMeasurement`; the nullable properties default to `$null` with types `double?`, `double?`, `int?`; the view shows check 12's header, `12.35` for 12.3456, and a blank `Load (ms)`; a Stale rebuild keeps `Generator` (a record stored through `InModuleScope`, its entry replaced, then `Get-Completer`).

Done when: check 12's type and view parts pass; the registration view header test (125) passes unchanged; `dotnet build` has zero warnings; the assembly test still reads 3.0.0.0.

### WP2 Measure-Completer

Owns s2 and the surface count in tests and manifest. After WP1.

Files: new `src/Public/Measure-Completer.ps1`, `src/Private/ConvertTo-CompleterInvocation.ps1` (choice 3), `src/Private/Invoke-CompleterMeasuredCall.ps1` (choice 4); `src/Private/Invoke-CompleterLazyStub.ps1` (choice 5); `CompleterActions.psd1` (after `Import-CompleterSet`); new `src/docs/CompleterActions/Measure-Completer.md` (four syntax blocks, every parameter, s2's synopsis, s6's three examples) and the list in `CompleterActions.md`; new `tests/CompleterMeasure.Tests.ps1` and `tests/Fixtures/Measure/` (a trusted lazy script with a 120 ms top-level sleep and two targets; one that throws; one that unregisters its own target); `tests/CompleterActions.Tests.ps1` (13 at 1812 and 378; `Measure-Completer` in the cases at 923 and 936, the latter piped with `-ErrorAction Stop`, since its input errors are non-terminating); `tests/CompleterClasses.Tests.ps1` (an output-type case).

Tests: checks 1 (Pester form) and 3 to 13. Check 3's streaming case counts calls in the second target's completer from a `ForEach-Object` downstream. Check 4 replays every line of appendix A run 2 against `TabExpansion2` through global fixture completers that store what they receive; the `name.exe`, full-path, and casing rows run on Windows only, skipped elsewhere with `the .exe and path forms are Windows names`. Check 7's native-fallback row runs where `Register-ArgumentCompleter` has `-NativeFallback` and is skipped elsewhere with `the native fallback completer exists on 7.6 and later`. Check 9's two `Stop` cases run in child processes from the pinned `pwsh`. Check 11 asserts a lower bound only.

Done when: checks 1, 3 to 13 pass; `CompleterLazyRegistration.Tests.ps1` and `CompleterReset.Tests.ps1` pass unchanged; the stub's diff touches only its parameters, help, and the return before line 193.

### WP3 The shared recorder and the capture

Owns s5 and s3.4, and the environment restore of s3.7 (choice 7). Day one.

Files: `src/Private/Import-CompleterScriptDefinition.ps1`; new fixtures in `tests/Fixtures/ImportCompleterScript/` (`CobraShapeCompleter.ps1`: a typed block variable, two helpers, `-CommandName` without `-Native`; `EveryCommandParameterCompleter.ps1`; `NativeFallbackCompleter.ps1`); `tests/CompleterImporter.Tests.ps1`. `src/Public/Import-CompleterScript.ps1` is unchanged.

Tests: check 22's Pester form (the cobra fixture under `-Trusted`, the strict refusal, s5's two texts on every engine); the `Text` set through `InModuleScope`: `using namespace`, `Invoke-Expression` reaching the recorder, each of the six neutralised commands recorded once and not run, `-Scope Global` aliases neutralised, an alias without a scope visible to the captured block, a non-terminating error failing, the module afterwards holding none of the recorder, the six functions, or the `Stop` preference, and the environment restored after a failure (an added and a changed variable).

Done when: those tests pass; every existing test in `CompleterImporter.Tests.ps1`, `CompleterLazyRegistration.Tests.ps1`, and `CompleterSet.Tests.ps1` passes unchanged, line 548 included.

### WP4 The generator runner and checks

Owns s3.1, s3.2, s3.3 (choice 8). Day one.

Files: new `src/Private/ConvertTo-CompleterGeneratorCommand.ps1`, `src/Private/Invoke-CompleterGenerator.ps1`, `src/Private/Assert-CompleterGeneratorScript.ps1`; `src/Private/Invoke-CompleterHelpProcess.ps1` (the truncation field); `src/Private/Resolve-CompleterHelpProbeApplication.ps1` (the `Reason` field); new `tests/CompleterGenerator.Tests.ps1` (`Describe 'Generator runner'`, through `InModuleScope`); new `tests/Fixtures/Generator/Write-GeneratorOutput.ps1` (prints a file's bytes to standard output and optional bytes to standard error, writes the marker, can sleep or leave a child holding its output, exits with a given code).

Tests: s3.1's table and every refusal of check 14; check 15 (the `.cmd` case skipped off Windows with `the .cmd rule exists only on Windows`); check 16's runner cases (the marker, the excerpt of five lines and a 600-character line, blank output, 1048577 and exactly 1048576 bytes, UTF-16 LE with a mark, the success warning, a 10-second sleep stopped at about 5 seconds, a held child); check 17's texts. A fake-runner case for the could-not-be-started text, which s12 leaves unchecked.

Done when: the runner and check halves of checks 14 to 17 pass; `CompleterHelpProbe.Tests.ps1` and `CompleterScaffold.Tests.ps1` pass unchanged.

### WP5 Register-Completer -FromGenerator and the other commands

Owns s3 (the parameter set, s3.5 to s3.9), s4, and s3.10's help text on the `Register-Completer` page. After WP1, WP3, and WP4.

Files: `src/Public/Register-Completer.ps1` (the `Generator` set with `-CommandName` mandatory and not from the pipeline, `[string] $FromGenerator`, choice 9, the messages of s3.2, s3.4, s3.5, s3.9, comment help); `src/Private/Resolve-CompleterRegistrationConflict.ps1` (choice 10); `src/Public/Reset-Completer.ps1` and `Export-CompleterSet.ps1` (choice 11); `src/docs/CompleterActions/Register-Completer.md` (the syntax block, the `-FromGenerator` entry, the set added to `-CommandName`, `-Force`, `-PassThru`); new fixtures in `tests/Fixtures/Generator/` (clap, cobra, `just` two-stage with its environment variable, typer; a `cademo` fixture with two native targets, a parameter one, an every-command one, and a native fallback; markers as s12 says); `tests/CompleterGenerator.Tests.ps1`.

Tests: checks 2 (Pester form, verbose order), 14 (binding and arguments reaching the program), 16 (nothing registered), 17 (markers), 18 to 21, 23, 24, and 25 except its `Measure-Completer` clause. Check 21's write failure replaces `Add-RuntimeCompleterRegistration` in module scope. Check 23 runs in a child process from the pinned `pwsh`. Every generator string is `"& '$pwshPath' -NoProfile -File '$fixture' ..."`, which exercises the `&` form and the space in `$PSHOME` on Windows runners.

Done when: those checks pass; the global function and alias tables and the CompleterActions function list are unchanged after every fixture; `CompleterActions.Tests.ps1` 1430 and 1472 (earlier targets of one call kept) pass unchanged, proving the other sets still write per target.

### WP6 Documentation and the cross-feature tests

Owns s6, s3.10's text in the about topic, checks 26 and 28, and check 25's `Measure-Completer` clause. After WP2 and WP5.

Files: the help pages s6 lists and their comment help; `en-US/about_Import_Completers.help.txt` and `en-US/about_Completer_Sets.help.txt` as s6 says; `README.md`; `.github/copilot-instructions.md` (lines 6 and 8); `CHANGELOG.md` (Unreleased); `tests/CompleterActions.Tests.ps1` (check 26, and the "resolves help for each parameter 3.2.0 adds" twin); `tests/CompleterGenerator.Tests.ps1` (the PSReadLine snapshot across `Measure-Completer` and every check 18 fixture; `Measure-Completer` on a generator record). `about_CompleterActions_Migration` is unchanged.

Done when: checks 26 and 28 and check 25's last clause pass; `Get-Help` for all thirteen commands resolves from the build; the changelog lists s1's two trusted-tier changes and s4's messages under Changed.

### WP7 Import-time non-regression (validator step)

Owns s7 and check 31. After WP6. Commits only `docs/roadmap-4.0/validation/milestone-2-benchmark.md` on the feature branch. Baseline: `git archive v3.1.0` extracted into `<scratch>\v3.1.0\CompleterActions`, `Invoke-Build -Task compile` there. Gate: `LazyNoHash` `RatioToBaseline` at most 1.05, up to four runs, the median deciding. Reported, not gated: `-FromGenerator` for `rustup` and `uv`, and a no-op completer's second-call `ElapsedMilliseconds`. A median above 1.05 stops the milestone before the pull request.

### WP8 Runtime validation (validator step)

After WP6, with the `powershell-runtime-validator` agent. Commits only `docs/roadmap-4.0/validation/milestone-2-runtime.md`. In fresh `pwsh -NoProfile` processes against the branch build, asserting `ModuleBase` first:

- the owner forms of checks 1 and 2 (`git` after the profile's set import; the roadmap's `rustup` line);
- check 29: each installed generator of appendix A run 3 returns at least one match from its target, key handlers unchanged; `pip` and `gh ... -s bash` refused with their texts;
- check 22's half against the 3.1.0 build (every trusted fixture, the array fixture included) and check 27's comparison of commands, sets, types, and property lists with it;
- check 30 in a scratch clone of PS_Completers;
- the full suite once with the Store `pwsh` alias first on `PATH`;
- the s8 rows it can reach (an installed 7.4 to 7.6 `pwsh`, the owner's WSL, and, if the owner runs them, the manual `Read-Host` and Ctrl+C and constrained-language runs); a row not reached is written as not run, with the reason.

A row that fails as specified is recorded as a failure and reported; the validator does not change a check to make it pass.

### WP9 Pull request and release (owner-run, agent-assisted)

See "Release recipe". The pull request body carries the WP7 table, the WP8 row list with a link to the validation file, any departure from this plan, and a pointer to "Owner decisions". It does not restate an exit criterion.

### Where each pinned surface place changes

The places s9 lists are not a package of their own, because the manifest-parity and export tests fail on the branch that adds `Measure-Completer.ps1` unless the count changes with it. The tested places go with the code (WP1: property lists, `Copy-CompleterRegistration`, the format file; WP2: manifest, export and help counts, the `OutputType` case, the InputObject and bare-key cases, the `CompleterActions.md` list). The untested ones and the parameter-help twin go to WP6; `docs/roadmap-4.0.md` is the owner's (s10).

## Order and parallelism

```text
Day one, in parallel:  WP1  WP3  WP4
Then, in parallel:     WP2 (after WP1)   WP5 (after WP1, WP3, WP4)
Then:                  WP6
Then:                  WP7, WP8
Then:                  WP9
```

Merge order into the feature branch: WP1, WP3, WP4, WP2, WP5, WP6. WP7 and WP8 commit on the feature branch itself. After each merge: the build in its own process, then the analyzer, then Pester in its own process; the next merge waits until all three are clean.

No two packages that run at the same time edit the same source or test file. The only shared files are the generated ones (`build/`, the help XML), which the merge rule regenerates. To keep WP2 and WP5 apart, the parameter-help twin and check 25's `Measure-Completer` clause sit in WP6.

| File | Packages | Why the order is safe |
| --- | --- | --- |
| `tests/CompleterActions.Tests.ps1` | WP2, WP6 | WP6 is cut after WP2 |
| `tests/CompleterClasses.Tests.ps1` | WP1, WP2 | WP2 is cut after WP1 |
| `tests/CompleterGenerator.Tests.ps1` | WP4, WP5, WP6 | created by WP4; WP5 and WP6 are cut after it in turn |
| `tests/Fixtures/Generator/` | WP4, WP5 | WP5 is cut after WP4 |
| `src/docs/CompleterActions/CompleterActions.md` | WP2, WP6 | WP6 is cut after WP2 |
| `src/docs/CompleterActions/Register-Completer.md` | WP5, WP6 | WP6 is cut after WP5 |
| `src/Private/Import-CompleterScriptDefinition.ps1` | WP3 | only WP3; WP5 calls it |
| `src/Public/Get-Completer.ps1` | WP1 | only WP1; WP2 calls it |
| `src/Core/`, the format file | WP1 | only WP1 |

## Verification checklist

- [ ] The documents gate prints nothing on the feature branch.
- [ ] The pre-PR commit check gives exactly one trailer line and no session line.
- [ ] Every check below has passed where it is marked.

| s12 item | Where it is verified |
| --- | --- |
| 1 Measure a command | WP2 Pester (`catool`); WP8 (`git`, owner form) |
| 2 Register a generator | WP5 Pester (`clapdemo`); WP8 (`rustup`) |
| 3 Binding and output, 5 Fake bound parameters, 6 Refused lines, 7 Missing and refused targets, 8 States, 9 Output and errors, 10 Counting, 11 Timing, 13 Neutral | WP2 Pester (9 in child processes) |
| 4 Derivation equals the engine | WP2 Pester, on every CI leg |
| 12 Record and view | WP1 Pester (type, view); WP2 Pester (`OutputType`) |
| 14 Binding and splitting | WP4 Pester (splitting, refusals); WP5 Pester (binding, arguments reach the program) |
| 15 Resolution | WP4 Pester |
| 16 Running | WP4 Pester (texts); WP5 Pester (nothing registered) |
| 17 Checks before running | WP4 Pester (texts); WP5 Pester (markers) |
| 18 Capture shapes and the module afterwards | WP3 Pester (capture, clean-up); WP5 Pester (end to end) |
| 19 Capture failures | WP3 Pester (texts, environment); WP5 Pester (nothing registered, `just` variable) |
| 20 Targets, 21 All or none, again, -Force | WP5 Pester |
| 22 Trusted recorder | WP3 Pester; WP8 (3.1.0 build comparison) |
| 23 -WhatIf and -Confirm | WP5 Pester (child process) |
| 24 The record | WP1 Pester (Stale keeps `Generator`); WP5 Pester |
| 25 The other commands | WP5 Pester; WP6 Pester (`Measure-Completer` clause) |
| 26 Help | WP6 Pester |
| 27 Surface | WP2 Pester (13 functions); WP8 (comparison with 3.1.0); release recipe (version lines) |
| 28 PSReadLine | existing snapshot tests; WP6 Pester (new one) |
| 29 Runtime validation | WP8 |
| 30 PS_Completers | WP8 |
| 31 Performance | WP7 |
| 32 Suite, lint, CI | every package's run steps; PR CI (eight legs) |
| Not checked: a generator that cannot be started | none by the spec; WP4 adds a fake-runner case for the text |
| Not checked: a blocking completer and Ctrl+C | none; WP8 records a manual run if the owner makes one |
| Not checked: compilation cost in the first call | none |
| Not checked: the known limits of s3.10 | none; WP5 and WP6 put them in the help |
| Not checked: constrained language mode | none; WP8 records a manual run if the owner makes one |

### Traceability: spec section to work package

| Spec section | Owner WP | Verified by |
| --- | --- | --- |
| s1 scope | none (summary) | WP8 (check 27) |
| s2.1 targets | WP2 | |
| s2.2 the command line | WP2 | every CI leg (check 4) |
| s2.3 the call | WP2 | |
| s2.4 states, native fallback | WP2 | 7.6 and later legs (check 7) |
| s2.5 the record | WP1 (type, view), WP2 (output) | |
| s2.6 errors per target | WP2 | |
| s3 parameter set, order of steps | WP5 | |
| s3.1 the generator string | WP4 | WP5 |
| s3.2 running the generator | WP4 | WP8 |
| s3.3 checking the text | WP4 | WP5, WP8 |
| s3.4 capture, recorder, neutralised commands, clean-up | WP3 | WP5, WP8 |
| s3.5 targets | WP5 | |
| s3.6 the record | WP1 (property), WP5 (values) | |
| s3.7 all or none, environment restore, again, -Force | WP5 (WP3 for the restore) | |
| s3.8 -WhatIf, -Confirm | WP5 | |
| s3.9 output and messages | WP5 | |
| s3.10 trust and known limits | WP5 (command help), WP6 (about topic) | |
| s4 other commands | WP5 (WP6 for `Measure-Completer`) | |
| s5 trusted recorder | WP3 | WP8 |
| s6 documentation | WP6 (entries in WP2, WP5) | |
| s7 performance | WP7 | |
| s8 Linux and older engines | every package (CI legs) | WP8 (rows it can reach) |
| s9 release | WP9 | |
| s9 surface list | see "Where each pinned surface place changes" | |
| s10 roadmap edits | owner, docs base | |
| s11 what stays | none (constraint on every package) | existing suite, WP8 |
| s12 acceptance criteria and rules not checked | checklist above | |
| s13 questions | answered 2026-12-06 | "Owner decisions" |

Every one of the 32 checks and the five unchecked rules has a row, and no spec section is without a package.

## Release recipe

The branch keeps `ModuleVersion = '3.1.0'` until the preview release commit. Release commits reach main through a pull request; the tag is pushed after the merge. A background session tags a release commit only after the owner has said to release. Steps marked **owner** are the owner's; the agent prepares them and stops. The remote is `origin`.

### Preview

1. Run the pre-PR commit check and the documents gate. Open the pull request from the feature branch to `main`. **Owner:** review and merge after the checklist is complete and CI is green on all eight legs.
2. On a branch `release/3.2.0-preview1` from the merged main:
   - in `CompleterActions.psd1`, `ModuleVersion = '3.2.0'` and `Prerelease = 'preview1'`, keeping CR LF;
   - in `CHANGELOG.md`, move the Unreleased entries under `## [3.2.0-preview1] - <date>`, leaving `## [Unreleased]` empty above it;
   - link block: `[Unreleased]: https://github.com/tstager/CompleterActions/compare/v3.2.0-preview1...HEAD` and `[3.2.0-preview1]: https://github.com/tstager/CompleterActions/compare/v3.1.0...v3.2.0-preview1`.
3. `pwsh -NoProfile -Command "Invoke-Build -Task build"`, then Pester in its own process with the Stop preamble.
4. Commit `chore(release): bump module version to 3.2.0-preview1` with the trailer; `git status --short` prints nothing.
5. Before the tag: the built manifest reports 3.2.0 with `Prerelease` `preview1`; the assembly version is 3.0.0.0 and its file version 3.2.0; `Select-String -Path CHANGELOG.md -Pattern '^## \[3\.2\.0-preview1\]', '^\[3\.2\.0-preview1\]: .*v3\.1\.0\.\.\.v3\.2\.0-preview1$'` matches both.
6. Open the release pull request (not docs-only, so CI runs). **Owner:** merge.
7. After `git pull origin main`, on the merge commit: `git tag v3.2.0-preview1 && pwsh -NoProfile -Command "Invoke-Build -Task release_check"`. The tag must be on HEAD, because `release_check` passes with only a warning without one (line 493). **Owner:** `git push origin v3.2.0-preview1`, then `gh run watch` on the Release run.
8. Confirm: `Find-PSResource CompleterActions -Repository PSGallery -Prerelease` lists `3.2.0-preview1`; `gh release view v3.2.0-preview1` shows a prerelease; `Install-PSResource CompleterActions -Prerelease` installs it after every `pwsh` holding the installed core assembly is closed; the first PS_Completers CI run after the publish installed it and passed (a red run is attributed first, by rerunning that suite locally against the preview and against 3.1.0).
9. **Owner:** the roadmap's milestone 2 row reads "Preview shipped <date> as v3.2.0-preview1"; update the live roadmap page and its RAG source.
10. The soak runs in the owner's profile, which uses `-FromGenerator` and `Measure-Completer` at least once, and on the PS_Completers CI.

### Stable

11. After a soak without a defect (a defect: fix on a branch, merge, repeat steps 2 to 10 as `preview2`), on a branch `release/3.2.0`: restore `# Prerelease = ''`; `## [3.2.0] - <date>` above the preview section with a promotion note; link block `[Unreleased]: .../compare/v3.2.0...HEAD` and `[3.2.0]: .../compare/v3.1.0...v3.2.0`.
12. Build, then Pester in its own process. Commit `chore(release): bump module version to 3.2.0`; check the version line and the two changelog patterns as in step 5.
13. Release pull request; **owner:** merge. After `git pull origin main`, on the merge commit: `git tag v3.2.0 && pwsh -NoProfile -Command "Invoke-Build -Task release_check"`; **owner:** `git push origin v3.2.0` and `gh run watch`.
14. Confirm: `Find-PSResource CompleterActions -Repository PSGallery` lists 3.2.0 without a label; `gh release list` shows it as Latest; `Install-PSResource CompleterActions -Version 3.2.0 -Reinstall` succeeds and imports.
15. **Owner:** the status row reads "3.2.0 released <date>"; make any s10 edit not yet made; update the live page and RAG source.

## Risks

1. **Executing generated text in the suite.** Every generator in the suite is a fixture `pwsh` script printing hand-written text; a test that ran `gh` or `rustup` would depend on the runner image. Real tools appear only in WP8.
2. **Child `pwsh` cost on the eight legs.** Each generator run starts a `pwsh`; WP4 and WP5 have about 45 such runs, and check 16's deadline case alone waits about 5 seconds. Tests share fixtures and avoid one process per assertion; a Test step that grows by more than about a minute a leg is noted in the review.
3. **Everything s8 marks not verified.** The cobra form stored as native on 7.4 to 7.6 (check 22); `-NativeFallback` on 7.4 and 7.5 (the recorder refuses it by name either way); the native fallback key on 7.6 (check 7); the engine's `$fakeBoundParameters` and error preference before 7.7 (checks 5 and 9 assert only what `Measure-Completer` does); the bare name answering `name.exe` before 7.7 (check 4, Windows legs); `Stopwatch` resolution on Linux (check 11 asserts a lower bound only); real generators on Linux (WP8, WSL). A red leg on one of these is attributed before code changes: the spec's statement may be what is wrong.
4. **Probed only on 7.7.0 on Windows.** Choice 4's call and choice 7's alias forwarding. `InvokeWithContext`, `2>&1`, and relative scopes exist on 7.4, but checks 9, 13, and 18 are the proof on each leg; WP2 and WP3 each open a draft pull request early so the eight legs see them before WP5 merges.
5. **The clean-up after capture.** Removing the recorder and the shadows from the module must not remove a function or variable the text itself defined under the same name; the text cannot define those names without replacing the shadows first, and check 18's tab-time cases show what remains. The capture's own variables keep the reserved `__CompleterActions` prefix.
6. **The environment restore.** It covers process environment variables only and runs only on failure (s3.7); a test sets and changes one in a failing fixture and checks both.
7. **The first change to a public type's property list.** `Generator` is appended, so 3.0 order holds, but a consumer that compares the whole list (an `Export-Csv` header) sees one more column. WP8 runs the PS_Completers suite; the changelog lists it under Added.
8. **The locked core assembly on Windows.** A `pwsh` holding `lib/` or `build/CompleterActions/lib` blocks the rebuild, or keeps the old type loaded so the new one seems missing. Close it first (`Get-Process pwsh` and its modules); never retry the build in a loop.
9. **OneDrive locks in a fresh worktree.** The build can fail once with `being used by another process`. One retry is allowed and recorded in the review note; a second failure is investigated.
10. **Tests that depend on which `pwsh` is first on `PATH`.** Every new child process and every generator string uses the pinned `$PSHOME` path (choice 12). The existing bare-name children (for example `CompleterClasses.Tests.ps1` line 152) are out of scope.
11. **The recorder change alters trusted imports.** s5 is deliberate; check 22 and WP8's comparison of every trusted fixture with the 3.1.0 build guard the rest.
12. **A fixture leaks global state into later tests.** Each `Describe` restores the runtime entries it touches and asserts the global function, alias, and variable tables in `AfterEach`.
13. **A package forgets a help entry or a syntax block.** The build's syntax check and the parameter-help test fail on its own branch.
14. **The branch build reports 3.1.0.** Checks that need 3.2.0 by name are the release recipe's.

## Owner decisions

The owner answered every s13 question as recommended on 2026-12-06. The branch name and who implements are still open.

| Item | Answer | Package it binds | Status |
| --- | --- | --- | --- |
| Q1 the `Generator` property | a string `Generator`, appended last | WP1 (type), WP5 (values) | decided 2026-12-06 |
| Q2 the `Command` set of `Measure-Completer` | add it, as the default | WP2 | decided 2026-12-06 |
| Q3 error preference in the measured call | always `Continue` | WP2 (choice 4) | decided 2026-12-06 |
| Q4 the trusted recorder | shared with `Import-CompleterScript -Trusted` | WP3 | decided 2026-12-06 |
| Q5 `-CommandName` with `-FromGenerator` | mandatory, names native targets | WP5 | decided 2026-12-06 |
| Q6 `Reset-Completer` on a generator record | refuse with a runnable `-Force` line | WP5 | decided 2026-12-06 |
| Q7 `Export-CompleterSet` | warn and leave out; a named failure when piped | WP5 | decided 2026-12-06 |
| Q8 all or none | `-FromGenerator` only | WP5 | decided 2026-12-06 |
| Q9 PSReadLine and session commands | neutralise with a warning | WP3 (capture), WP5 (warnings) | decided 2026-12-06 |
| Q10 the static refusals of s3.3 | keep all three | WP4 | decided 2026-12-06 |
| Q11 admitting `Invoke-Expression` | admit it | WP4 | decided 2026-12-06 |
| Q12 a non-terminating error during capture | fail the call | WP3 | decided 2026-12-06 |
| Q13 the same generator again | no-op on the same `Generator` and text | WP5 (choice 10) | decided 2026-12-06 |
| Q14 environment after a failed capture | restore it | WP3 | decided 2026-12-06 |
| Q15 `.cmd` shims on Windows | refused in 3.2.0 | WP4 (and WP5 help) | decided 2026-12-06 |
| Q16 the generator's deadline | the probe's 5 seconds, no parameter | WP4 | decided 2026-12-06 |
| Q17 matches on the measurement | `ResultCount` only | WP1, WP2 | decided 2026-12-06 |
| Q18 repetition | one call per target | WP2 | decided 2026-12-06 |
| Q19 a timeout for a measured completer | none | WP2 | decided 2026-12-06 |
| Q20 `ShouldProcess` on `Measure-Completer` | none | WP2 | decided 2026-12-06 |
| Q21 a Stale or Failed target replaced at runtime | call the live entry, report Conflicted | WP2 | decided 2026-12-06 |
| Q22 a target with no registration | non-terminating `CompleterMeasureFailed` | WP2 | decided 2026-12-06 |
| Q23 the roadmap edits | in the docs base commit | none (owner's edits) | decided 2026-12-06 |
| The implementation branch | `feat/3.2.0-diagnostics-and-generators`, proposed | all | open |
| Who implements | the owner's call; the owner's stated preference for fix work is Opus implementers in parallel worktrees, adversarial review capped at two rounds, and a final review | all | open |
| Commit trailer | exactly `Co-Authored-By: <model name> <noreply@anthropic.com>` for the model that wrote the commit, no session line | all | settled |

The larger effects of another answer: Q2 drops the `Command` set and changes check 1's form (WP2); Q3 shields only the local preference and changes check 9 (WP2); Q4 leaves the `Script` set's recorder as it is (WP3, check 22); Q8 moves choice 9 into every set and changes the tests at 1430 and 1472 (WP5); Q9 turns WP3's no-op functions into a parse-time refusal in WP4; Q11 adds a refusal to WP4 and drops the `just` fixture's success path; Q12 turns the capture's errors into warnings (WP3, WP5); Q13 removes choice 10; Q14 removes the restore from WP3; Q15's alternative adds a `cmd.exe` path to WP4; Q16, Q18, Q19, and Q20 each add a parameter and its help to WP4 or WP2.

## Rulings after implementation (2026-12-07)

The owner ruled on the sixteen open items the final reviews left. The table is the record; the spec carries the behaviour (its section 14.2).

| Item | Ruling | Where it lands |
| --- | --- | --- |
| 1 An output item whose `ToString()` throws | counts in `DiscardedCount` | code and tests, spec s2.3, check 10 |
| 2 A `break` or `continue` to a label the text does not define | refused before running | code and tests, spec s3.3 item 5, check 17 |
| 3 `$ErrorActionPreference` in the capture | stays `Stop` and read-only | spec s3.4 |
| 4 The spec body | folded in place; s14 is a change record | spec |
| 5 The completer's errors in `$Error` | left; documented | help, spec s2.3 |
| 6 The counting cost (about 21 microseconds per plain item) | accepted | none |
| 7 CI time (the Test step grew 1 to 4.7 minutes per leg) | accepted for the preview | follow-up 1 below |
| 8 The cost of a `-FromGenerator` call | the preview ships eager | follow-ups 2 and 3 below |
| 9 The view and the culture | the view keeps the current culture; its test is culture-independent | tests, check 12 |
| 10 Check 4 on Linux | the rows that are not Windows-specific run there | tests, check 4 |
| 11 The `winget` test deadline (commit `7efbfbb`) | stays in the pull request | none |
| 12 Commit trailers | each commit names the model that wrote it; a branch may carry more than one | the commit rule below |
| 13 The 7.7 fallback sentence in the help | kept; added to the spec | spec s2.3 |
| 14 A lone empty-string item | the 7.7 rule on every engine; documented | spec s2.3, help |
| 15 The dash forms of a parameter target | patched to follow the engine before the preview | code and tests, spec s2.2, checks 4 and 6 |
| 16 Departures from this plan | accepted | the list below |

**Accepted departures.** Two private functions outside the file lists (`src/Private/Get-CompleterFakeBoundParameter.ps1`, `src/Private/Resolve-CompleterGeneratorApplication.ps1`); the success warning is written by `Invoke-CompleterGenerator` and the neutralised-command warnings by `Import-CompleterScriptDefinition`, not by `Register-Completer`; `.github/copilot-instructions.md` was edited; `src/Public/Import-CompleterScript.ps1` changed in its comment help only; `tests/CompleterHelpProbe.Tests.ps1` gives the real `winget` probe a 30-second deadline.

**The commit rule, restated.** Milestone 1's pre-PR check expected one trailer line across a branch. For this milestone each commit ends with exactly one trailer naming the model that wrote it, and the branch as a whole may name several models. No session line, as before.

**Follow-ups owed before stable 3.2.0,** none of which blocks the preview:

1. Measure which tests account for the longer CI Test step and trim what is cheap to trim.
2. Make the static checks of the generator's output cheaper without changing behaviour (the timing study put about 210 ms of `uv`'s 363 ms there).
3. Run an isolating experiment on the one-time cost of about 330 ms that the first `-FromGenerator` call in a process pays, before deciding whether to move that path into the compiled core.

The timing record is `%LOCALAPPDATA%\Temp\m32\scratch\perf\fromgenerator-timing.md`.
## Spec points still open

The eight points raised on the first draft are resolved in the spec. These remain; none blocks the plan, which takes the reading given.

1. **s3.4, the alias scopes "run in the capture module" and "passed to the real cmdlet unchanged".** A proxy is a function, so forwarding a scope unchanged moves it one level in: `-Scope 1` from the proxy is the module's script scope, not the global one s3.10 describes. The plan forwards one level out (choice 7), which gives the effect the spec states; on 7.7.0 that was probed for no scope and `1`, not for `Private`.
2. **Check 4's Windows-only rows and check 7's native-fallback row give no skip reason.** The plan gives `the .exe and path forms are Windows names` and `the native fallback completer exists on 7.6 and later`.
3. **s2.4, recognising the native fallback target.** Only the 7.7.0 key is recorded. The plan compares `RuntimeKey` with that literal; if 7.6 uses another key, check 7 on that leg shows it.

## Estimated new Pester tests

| Package | File | New `It` blocks (estimate) |
| --- | --- | --- |
| WP1 | `CompleterClasses` | 5, plus 2 modified |
| WP2 | `CompleterMeasure` (new), `CompleterActions`, `CompleterClasses` | 42, plus 4 modified |
| WP3 | `CompleterImporter` | 14 |
| WP4 | `CompleterGenerator` (new) | 28 |
| WP5 | `CompleterGenerator` | 36 |
| WP6 | `CompleterActions`, `CompleterGenerator` | 7 |
| Total | | about 130 |

That takes the suite from 652 `It` blocks in 14 files to about 780 in 16. The number is an estimate, not a gate.
