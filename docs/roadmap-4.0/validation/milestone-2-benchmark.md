# Milestone 2 import benchmark (WP7, spec section 7, check 31)

Run on 2026-12-07 at branch commit `7efbfbb` (`feat/3.2.0-diagnostics-and-generators`), pwsh 7.7.0 (.NET 11.0.0) on Microsoft Windows 11 Pro 10.0.26300, dotnet SDK 10.0.404, PS_Completers at `a5a7d93` (`master`, 176 scripts, 372 targets), read through a scratch clone. The baseline is the 3.1.0 build compiled from tag `v3.1.0` (`4079460`). Before the run, `Invoke-Build -Task build` passed in its own process on the branch (0 errors, 0 warnings); it changed only the `Generated on` comment of `build/CompleterActions/CompleterActions.psd1`, which was restored with `git checkout`, so `git status` was clean and the committed `build/` was current. No `pwsh` of mine held the branch build or the baseline build imported when the build started. Other `pwsh` processes from earlier sessions were present on the machine; their load was not measured.

Every `<scratch>` below is `C:\Users\Trent\AppData\Local\Temp\m32\scratch\wp7`, outside the repository. Each step ran in its own `pwsh -NoProfile`. The harness scripts were scratch files and are not committed.

## Setup

```powershell
git -c core.longpaths=true clone C:\Users\Trent\OneDrive\Documents\PowerShell\Completers <scratch>\PS_Completers
New-Item -ItemType Directory -Path <scratch>\v3.1.0\CompleterActions -Force | Out-Null
git archive --format=tar -o <scratch>\v3.1.0.tar v3.1.0
tar -x -f <scratch>\v3.1.0.tar -C <scratch>\v3.1.0\CompleterActions
Set-Location <scratch>\v3.1.0\CompleterActions; Invoke-Build -Task compile
```

The archive went through a file rather than a pipe; the extracted tree is the same. `tar` is `C:\WINDOWS\system32\tar.exe`. The compile step built `CompleterActions.Core.dll` with 0 warnings and 0 errors and filled `build\CompleterActions\lib`. The baseline manifest reports `ModuleVersion` 3.1.0. The clone holds 176 `*_completer.ps1` files.

## Gate run

```powershell
.\tools\Measure-CompleterStartup.ps1 -CompleterRoot <scratch>\PS_Completers -BaselineModulePath <scratch>\v3.1.0\CompleterActions\build\CompleterActions -Iterations 10
```

`-ModulePath` was the default, the branch's `build/CompleterActions`. The tool ran from the repository root through a scratch script that captured its output with `Out-String -Width 200`, so its rows print in list form; the values are the tool's. The run took from 00:53:33 to 00:55:24 local time. One run was taken; its `LazyNoHash` `RatioToBaseline` is at or under 1.05, so the run rule of section 7 needs no further runs.

```text
Module: C:\Users\Trent\AppData\Local\Temp\m32\INT\CompleterActions\build\CompleterActions
Baseline: C:\Users\Trent\AppData\Local\Temp\m32\scratch\wp7\v3.1.0\CompleterActions\build\CompleterActions
Scripts: 176, targets: 372, samples per leg: 10
Set: 176 entries, 176 Hash lines. No-Hash copy: 176 entries, 0 Hash lines.

Leg             : Eager
Scripts         : 176
Targets         : 372
Samples         : 10
MedianMs        : 4485.3
MinMs           : 4019.2
MaxMs           : 4722.8
RatioToEager    : 1
RatioToBaseline : 2.57

Leg             : Baseline
Scripts         : 176
Targets         : 372
Samples         : 10
MedianMs        : 1743.5
MinMs           : 1692.2
MaxMs           : 1913.2
RatioToEager    : 0.39
RatioToBaseline : 1

Leg             : Lazy
Scripts         : 176
Targets         : 372
Samples         : 10
MedianMs        : 1064.9
MinMs           : 1020.7
MaxMs           : 1161.9
RatioToEager    : 0.24
RatioToBaseline : 0.61

Leg             : LazyNoHash
Scripts         : 176
Targets         : 372
Samples         : 10
MedianMs        : 1752.9
MinMs           : 1663.5
MaxMs           : 1959.7
RatioToEager    : 0.39
RatioToBaseline : 1.01
```

`LazyNoHash` against `Baseline`: 1752.9 / 1743.5 ms = 1.005 (the tool prints 1.01).

The `Lazy` row is reported, not gated: 1064.9 ms, 0.61 of the `Baseline` median in the same run.

## Reported, not gated

Each sample is a fresh `pwsh -NoProfile -NonInteractive -File` child, started as the running `$PSHOME\pwsh.exe`, which imports the branch build by path, asserts `ModuleBase`, and times one call with a `Stopwatch`. `Import-Module` is outside the stopwatch. Ten samples per row.

`Register-Completer -CommandName <name> -FromGenerator '<generator>' -PassThru`, with the real installed tools. The span includes starting the generator process, reading its whole output, parsing it, and registering; every sample returned one record in state Active.

| Generator | Median ms | Min ms | Max ms |
| --- | --- | --- | --- |
| `rustup completions powershell` | 329.5 | 311.4 | 412.1 |
| `uv generate-shell-completion powershell` | 596.4 | 565.0 | 2403.7 |

The `uv` maximum is its first sample (2403.7 ms, a cold start of the generator); the other nine lie between 565.0 and 663.5 ms.

`Measure-Completer -CommandName noopcmd` twice in one process, for a native completer `{ param($w, $a, $c) }` registered with `Register-Completer -Native`. The second call's `ElapsedMilliseconds` is the command's own overhead inside the timed span.

| Call | Median ms | Min ms | Max ms |
| --- | --- | --- | --- |
| First | 2.675 | | |
| Second | 0.04 | 0.03 | 0.21 |

## Criteria

| Criterion | Expected | Measured | Result |
| --- | --- | --- | --- |
| `LazyNoHash` `RatioToBaseline`, by the section 7 run rule | at most 1.05 | 1.005 on run 1 of 1 (1752.9 / 1743.5 ms) | Pass |
| `Lazy` `RatioToBaseline` | reported, not gated | 0.61 (1064.9 / 1743.5 ms) | Reported |
| `Register-Completer -FromGenerator` for `rustup` | reported, not gated | median 329.5 ms over ten fresh processes | Reported |
| `Register-Completer -FromGenerator` for `uv` | reported, not gated | median 596.4 ms over ten fresh processes | Reported |
| `Measure-Completer` no-op completer, second call | reported, not gated | median 0.04 ms over ten fresh processes | Reported |
