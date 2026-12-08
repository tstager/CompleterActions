BeforeAll {
    function Invoke-TestRuntimeCompleterCleanup
    {
        param(
            [Parameter(Mandatory)]
            [string] $CommandName,

            [Parameter()]
            [string] $ParameterName,

            [Parameter(Mandatory)]
            [ValidateSet('Parameter', 'Native')]
            [string] $CompleterType
        )

        $engineField = $ExecutionContext.GetType().GetField(
            '_context',
            [System.Reflection.BindingFlags]::Instance -bor [System.Reflection.BindingFlags]::NonPublic
        )

        if ($null -eq $engineField)
        {
            return
        }

        $engineExecutionContext = $engineField.GetValue($ExecutionContext)
        if ($null -eq $engineExecutionContext)
        {
            return
        }

        $bindingFlags = [System.Reflection.BindingFlags]::Instance -bor
            [System.Reflection.BindingFlags]::NonPublic -bor
            [System.Reflection.BindingFlags]::Public

        $propertyName = if ($CompleterType -eq 'Native') { 'NativeArgumentCompleters' } else { 'CustomArgumentCompleters' }
        $property = $engineExecutionContext.GetType().GetProperty($propertyName, $bindingFlags)
        if ($null -eq $property)
        {
            return
        }

        $registrations = $property.GetValue($engineExecutionContext)
        $targetKey = if ($CompleterType -eq 'Native') { $CommandName } else { '{0}:{1}' -f $CommandName, $ParameterName }

        foreach ($candidateKey in @($registrations.Keys))
        {
            if ($candidateKey -ieq $targetKey)
            {
                $null = $registrations.Remove($candidateKey)
                break
            }
        }
    }

    $script:CompleterImporterFixtureRoot = Join-Path -Path $PSScriptRoot -ChildPath 'Fixtures\ImportCompleterScript'
}

Describe 'Completer script importer public API' {
    BeforeEach {
        Remove-Module -Name 'CompleterActions' -Force -ErrorAction SilentlyContinue

        foreach ($cleanupTarget in @(
            @{ CommandName = 'Test-ImportedFixtureTool'; ParameterName = 'Name'; CompleterType = 'Parameter' },
            @{ CommandName = 'Test-ImportedOne'; ParameterName = 'Name'; CompleterType = 'Parameter' },
            @{ CommandName = 'Test-ImportedTwo'; ParameterName = 'Name'; CompleterType = 'Parameter' },
            @{ CommandName = 'Test-ImportedArrayOne'; ParameterName = 'Name'; CompleterType = 'Parameter' },
            @{ CommandName = 'Test-ImportedArrayOne'; ParameterName = 'Path'; CompleterType = 'Parameter' },
            @{ CommandName = 'Test-ImportedArrayTwo'; ParameterName = 'Name'; CompleterType = 'Parameter' },
            @{ CommandName = 'Test-ImportedArrayTwo'; ParameterName = 'Path'; CompleterType = 'Parameter' },
            @{ CommandName = 'importfixture'; CompleterType = 'Native' },
            @{ CommandName = 'importfixture.exe'; CompleterType = 'Native' },
            @{ CommandName = 'locationfixture'; CompleterType = 'Native' },
            @{ CommandName = 'namespacefixture'; CompleterType = 'Native' }
        ))
        {
            Invoke-TestRuntimeCompleterCleanup @cleanupTarget
        }

        Remove-Item -Path 'Function:\Test-ImportedFixtureTool' -ErrorAction SilentlyContinue
        Remove-Item -Path 'Function:\Test-ImportedOne' -ErrorAction SilentlyContinue
        Remove-Item -Path 'Function:\Test-ImportedTwo' -ErrorAction SilentlyContinue
        Remove-Item -Path 'Function:\Test-ImportedArrayOne' -ErrorAction SilentlyContinue
        Remove-Item -Path 'Function:\Test-ImportedArrayTwo' -ErrorAction SilentlyContinue

        Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\CompleterActions.psd1') -Force | Out-Null

        function Test-ImportedFixtureTool
        {
            [CmdletBinding()]
            param(
                [string] $Name
            )
        }

        function Test-ImportedOne
        {
            [CmdletBinding()]
            param(
                [string] $Name
            )
        }

        function Test-ImportedTwo
        {
            [CmdletBinding()]
            param(
                [string] $Name
            )
        }

        function Test-ImportedArrayOne
        {
            [CmdletBinding()]
            param(
                [string] $Name,
                [string] $Path
            )
        }

        function Test-ImportedArrayTwo
        {
            [CmdletBinding()]
            param(
                [string] $Name,
                [string] $Path
            )
        }
    }

    AfterEach {
        foreach ($cleanupTarget in @(
            @{ CommandName = 'Test-ImportedFixtureTool'; ParameterName = 'Name'; CompleterType = 'Parameter' },
            @{ CommandName = 'Test-ImportedOne'; ParameterName = 'Name'; CompleterType = 'Parameter' },
            @{ CommandName = 'Test-ImportedTwo'; ParameterName = 'Name'; CompleterType = 'Parameter' },
            @{ CommandName = 'Test-ImportedArrayOne'; ParameterName = 'Name'; CompleterType = 'Parameter' },
            @{ CommandName = 'Test-ImportedArrayOne'; ParameterName = 'Path'; CompleterType = 'Parameter' },
            @{ CommandName = 'Test-ImportedArrayTwo'; ParameterName = 'Name'; CompleterType = 'Parameter' },
            @{ CommandName = 'Test-ImportedArrayTwo'; ParameterName = 'Path'; CompleterType = 'Parameter' },
            @{ CommandName = 'importfixture'; CompleterType = 'Native' },
            @{ CommandName = 'importfixture.exe'; CompleterType = 'Native' },
            @{ CommandName = 'locationfixture'; CompleterType = 'Native' },
            @{ CommandName = 'namespacefixture'; CompleterType = 'Native' }
        ))
        {
            Invoke-TestRuntimeCompleterCleanup @cleanupTarget
        }

        Remove-Item -Path 'Function:\Test-ImportedFixtureTool' -ErrorAction SilentlyContinue
        Remove-Item -Path 'Function:\Test-ImportedOne' -ErrorAction SilentlyContinue
        Remove-Item -Path 'Function:\Test-ImportedTwo' -ErrorAction SilentlyContinue
        Remove-Item -Path 'Function:\Test-ImportedArrayOne' -ErrorAction SilentlyContinue
        Remove-Item -Path 'Function:\Test-ImportedArrayTwo' -ErrorAction SilentlyContinue

        Remove-Module -Name 'CompleterActions' -Force -ErrorAction SilentlyContinue
    }

    It 'keeps the script location on the imported block so $PSScriptRoot and $PSCommandPath resolve (<Name>)' -TestCases @(
        @{ Name = 'strict'; Trusted = $false; Lazy = $false },
        @{ Name = 'trusted'; Trusted = $true; Lazy = $false },
        @{ Name = 'lazy'; Trusted = $false; Lazy = $true }
    ) {
        param(
            [bool] $Trusted,
            [bool] $Lazy
        )

        $fixturePath = Join-Path -Path $script:CompleterImporterFixtureRoot -ChildPath 'ScriptLocationCompleter.ps1'
        $inputScript = 'locationfixture '

        . $fixturePath
        $direct = TabExpansion2 -InputScript $inputScript -CursorColumn $inputScript.Length
        @($direct.CompletionMatches.CompletionText) | Should -Be @($script:CompleterImporterFixtureRoot, $fixturePath) -Because 'the dot-sourced script is the baseline'
        Invoke-TestRuntimeCompleterCleanup -CommandName 'locationfixture' -CompleterType 'Native'

        if ($Lazy)
        {
            $null = Register-Completer -LiteralPath $fixturePath -Lazy
        }
        else
        {
            $imported = @(Import-CompleterScript -LiteralPath $fixturePath -Trusted:$Trusted)

            $imported.Count | Should -Be 1
            $imported[0].ScriptBlock.File | Should -Be $fixturePath
            $imported[0].ScriptBlock.Module | Should -Not -BeNullOrEmpty
            @(& $imported[0].ScriptBlock '' $null 0 | ForEach-Object { $_.CompletionText }) | Should -Be @($script:CompleterImporterFixtureRoot, $fixturePath)

            $null = $imported | Register-Completer
        }

        $completion = TabExpansion2 -InputScript $inputScript -CursorColumn $inputScript.Length
        @($completion.CompletionMatches.CompletionText) | Should -Be @($script:CompleterImporterFixtureRoot, $fixturePath)

        $record = Get-Completer -CommandName 'locationfixture' -Native
        $record.State | Should -Be 'Active'
        $record.ScriptBlock.File | Should -Be $fixturePath
        $record.ScriptBlock.Module | Should -Not -BeNullOrEmpty
        $record.Trusted | Should -Be $Trusted

        @(Test-CompleterRegistration -CommandName 'locationfixture' -Native -InputText $inputScript | ForEach-Object { $_.CompletionText }) | Should -Be @($script:CompleterImporterFixtureRoot, $fixturePath)
    }

    It 'executes the revision the strict grammar validated when the file changes after validation (<Name>)' -TestCases @(
        @{ Name = 'eager import'; Lazy = $false },
        @{ Name = 'first-tab load'; Lazy = $true }
    ) {
        param(
            [bool] $Lazy
        )

        $scriptPath = Join-Path -Path $TestDrive -ChildPath 'RevisionSwap_completer.ps1'
        $revisionTemplate = @'
Register-ArgumentCompleter -Native -CommandName 'locationfixture' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    $null = $wordToComplete, $commandAst, $cursorPosition

    foreach ($completionText in @('{0}', $PSScriptRoot, $PSCommandPath))
    {
        [System.Management.Automation.CompletionResult]::new($completionText, $completionText, 'ParameterValue', $completionText)
    }
}
'@
        $revisionOne = $revisionTemplate.Replace('{0}', 'revision-one')
        $revisionTwo = $revisionTemplate.Replace('{0}', 'revision-two')
        $expected = @('revision-one', $TestDrive, $scriptPath)
        $inputScript = 'locationfixture '

        Set-Content -LiteralPath $scriptPath -Value $revisionOne -Encoding utf8

        if ($Lazy)
        {
            $null = Register-Completer -LiteralPath $scriptPath -Lazy
        }

        # The shim saves the second revision as soon as the grammar has parsed the first, which
        # is the moment a concurrent save would land between validation and execution.
        & (Get-Module -Name 'CompleterActions') {
            param($SwapPath, $SwapContents)

            $script:TestParseFunction = ${function:Get-CompleterScriptParseResult}
            $script:TestSwapPath = $SwapPath
            $script:TestSwapContents = $SwapContents
            $script:TestSwapCount = 0

            function script:Get-CompleterScriptParseResult
            {
                param($LiteralPath, $Script)

                $parseResult = & $script:TestParseFunction @PSBoundParameters
                Set-Content -LiteralPath $script:TestSwapPath -Value $script:TestSwapContents -Encoding utf8
                $script:TestSwapCount++
                $parseResult
            }
        } $scriptPath $revisionTwo

        if ($Lazy)
        {
            $completion = TabExpansion2 -InputScript $inputScript -CursorColumn $inputScript.Length
            @($completion.CompletionMatches.CompletionText) | Should -Be $expected
        }
        else
        {
            $imported = @(Import-CompleterScript -LiteralPath $scriptPath)

            $imported.Count | Should -Be 1
            $imported[0].ScriptBlock.File | Should -Be $scriptPath
            @(& $imported[0].ScriptBlock '' $null 0 | ForEach-Object { $_.CompletionText }) | Should -Be $expected
        }

        & (Get-Module -Name 'CompleterActions') { $script:TestSwapCount } | Should -Be 1 -Because 'the swap must happen between validation and execution'
        Get-Content -LiteralPath $scriptPath -Raw | Should -Match 'revision-two' -Because 'the file on disk holds the second revision'

        if ($Lazy)
        {
            $record = Get-Completer -CommandName 'locationfixture' -Native
            $record.State | Should -Be 'Active'
            $record.ScriptBlock.File | Should -Be $scriptPath
        }
    }

    It 'runs the script at a bracketed literal path, not a sibling the brackets match as a wildcard (<Name>)' -TestCases @(
        @{ Name = 'bracketed folder, strict'; Script = '[x]/Bracket_completer.ps1'; Sibling = 'x/Bracket_completer.ps1'; Trusted = $false; Lazy = $false },
        @{ Name = 'bracketed folder, trusted'; Script = '[x]/Bracket_completer.ps1'; Sibling = 'x/Bracket_completer.ps1'; Trusted = $true; Lazy = $false },
        @{ Name = 'bracketed file name, strict'; Script = '[x]_completer.ps1'; Sibling = 'x_completer.ps1'; Trusted = $false; Lazy = $false },
        @{ Name = 'bracketed folder, first-tab load'; Script = '[x]/Bracket_completer.ps1'; Sibling = 'x/Bracket_completer.ps1'; Trusted = $false; Lazy = $true },
        @{ Name = 'backtick and bracket in the file name, strict'; Script = 'c`d[x]_completer.ps1'; Sibling = 'cdx_completer.ps1'; Trusted = $false; Lazy = $false },
        @{ Name = 'backtick and bracket in the folder, trusted'; Script = 'c`d[x]/Bracket_completer.ps1'; Sibling = 'cdx/Bracket_completer.ps1'; Trusted = $true; Lazy = $false },
        @{ Name = 'backtick in the folder, bracketed file name, first-tab load'; Script = 'tw`o/[x]_completer.ps1'; Sibling = 'tw`o/x_completer.ps1'; Trusted = $false; Lazy = $true }
    ) {
        param(
            [string] $Script,
            [string] $Sibling,
            [bool] $Trusted,
            [bool] $Lazy
        )

        $template = @'
Register-ArgumentCompleter -Native -CommandName 'locationfixture' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    $null = $wordToComplete, $commandAst, $cursorPosition

    foreach ($completionText in @('{0}', $PSCommandPath))
    {
        [System.Management.Automation.CompletionResult]::new($completionText, $completionText, 'ParameterValue', $completionText)
    }
}
'@
        # '[x]' as a wildcard matches 'x' and a backtick escapes the next character, so
        # each case has a sibling the path would find if it were read as a pattern.
        $scriptPath = Join-Path -Path $TestDrive -ChildPath $Script
        $siblingPath = Join-Path -Path $TestDrive -ChildPath $Sibling

        foreach ($fixture in @(@{ Path = $scriptPath; Text = 'requested-file' }, @{ Path = $siblingPath; Text = 'sibling-file' }))
        {
            $null = [System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($fixture.Path))
            Set-Content -LiteralPath $fixture.Path -Value $template.Replace('{0}', $fixture.Text) -Encoding utf8
        }

        $scriptPath = (Get-Item -LiteralPath $scriptPath).FullName
        $expected = @('requested-file', $scriptPath)

        if ($Lazy)
        {
            $null = Register-Completer -LiteralPath $scriptPath -Lazy

            $inputScript = 'locationfixture '
            $completion = TabExpansion2 -InputScript $inputScript -CursorColumn $inputScript.Length
            @($completion.CompletionMatches.CompletionText) | Should -Be $expected

            $record = Get-Completer -CommandName 'locationfixture' -Native
            $record.State | Should -Be 'Active'
            $record.ScriptBlock.File | Should -Be $scriptPath
        }
        else
        {
            $imported = @(Import-CompleterScript -LiteralPath $scriptPath -Trusted:$Trusted)

            $imported.Count | Should -Be 1
            $imported[0].ScriptBlock.File | Should -Be $scriptPath
            @(& $imported[0].ScriptBlock '' $null 0 | ForEach-Object { $_.CompletionText }) | Should -Be $expected
        }
    }

    It 'reports a script that cannot be read as a file read error, not as a grammar finding (<Name>)' -TestCases @(
        @{ Name = 'eager import'; Lazy = $false },
        @{ Name = 'first-tab load'; Lazy = $true }
    ) {
        param(
            [bool] $Lazy
        )

        $scriptPath = Join-Path -Path $TestDrive -ChildPath 'Unreadable_completer.ps1'
        Set-Content -LiteralPath $scriptPath -Encoding utf8 -Value @'
Register-ArgumentCompleter -Native -CommandName 'locationfixture' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    $null = $wordToComplete, $commandAst, $cursorPosition

    'unreadable'
}
'@

        if ($Lazy)
        {
            $null = Register-Completer -LiteralPath $scriptPath -Lazy
        }

        # An exclusive handle is what an editor, a sync client or a scanner holding the file
        # looks like to the importer: the path resolves, but reading it fails.
        $lock = [System.IO.FileStream]::new($scriptPath, 'Open', 'ReadWrite', 'None')
        try
        {
            try
            {
                $null = [System.IO.File]::ReadAllText($scriptPath)
                Set-ItResult -Skipped -Because 'this platform does not enforce an exclusive file share between handles'
                return
            }
            catch [System.IO.IOException]
            {
                $null = $_
            }

            $expectedMessage = '*Line 0, column 0 (ParseError): The file could not be read:*'

            if ($Lazy)
            {
                $inputScript = 'locationfixture '
                $completion = TabExpansion2 -InputScript $inputScript -CursorColumn $inputScript.Length
                @($completion.CompletionMatches.CompletionText) | Should -Not -Contain 'unreadable'

                $record = Get-Completer -CommandName 'locationfixture' -Native
                $record.State | Should -Be 'Failed'
                $record.LoadError | Should -BeLike $expectedMessage
                $record.LoadError | Should -Not -BeLike '*Register-ArgumentCompleter call*'
            }
            else
            {
                $failure = { Import-CompleterScript -LiteralPath $scriptPath } | Should -Throw -PassThru
                $failure.Exception.Message | Should -BeLike $expectedMessage
                $failure.Exception.Message | Should -Not -BeLike '*Register-ArgumentCompleter call*'
            }
        }
        finally
        {
            $lock.Dispose()
        }
    }

    It 'resolves the types a top-level using namespace statement names inside the imported block (<Name>)' -TestCases @(
        @{ Name = 'strict'; Trusted = $false; Lazy = $false },
        @{ Name = 'trusted'; Trusted = $true; Lazy = $false },
        @{ Name = 'lazy'; Trusted = $false; Lazy = $true }
    ) {
        param(
            [bool] $Trusted,
            [bool] $Lazy
        )

        $fixturePath = Join-Path -Path $script:CompleterImporterFixtureRoot -ChildPath 'UsingNamespaceCompleter.ps1'
        $inputScript = 'namespacefixture ns-'
        $expected = @('ns-alpha', 'ns-beta')

        . $fixturePath
        $direct = TabExpansion2 -InputScript $inputScript -CursorColumn $inputScript.Length
        @($direct.CompletionMatches.CompletionText) | Should -Be $expected -Because 'the dot-sourced script is the baseline'
        Invoke-TestRuntimeCompleterCleanup -CommandName 'namespacefixture' -CompleterType 'Native'
        Remove-Item -Path 'Function:\Get-UsingNamespaceCompletionValue' -ErrorAction SilentlyContinue

        if ($Lazy)
        {
            $null = Register-Completer -LiteralPath $fixturePath -Lazy
        }
        else
        {
            $imported = @(Import-CompleterScript -LiteralPath $fixturePath -Trusted:$Trusted)

            $imported.Count | Should -Be 1
            $imported[0].ScriptBlock.File | Should -Be $fixturePath
            @(& $imported[0].ScriptBlock 'ns-' $null 0 | ForEach-Object { $_.CompletionText }) | Should -Be $expected

            $null = $imported | Register-Completer
        }

        Get-Command -Name 'Get-UsingNamespaceCompletionValue' -ErrorAction SilentlyContinue | Should -BeNullOrEmpty -Because 'the helper lives in the capture module, not the caller scope'

        $completion = TabExpansion2 -InputScript $inputScript -CursorColumn $inputScript.Length
        @($completion.CompletionMatches.CompletionText) | Should -Be $expected

        $record = Get-Completer -CommandName 'namespacefixture' -Native
        $record.State | Should -Be 'Active'
        $record.Trusted | Should -Be $Trusted

        @(Test-CompleterRegistration -CommandName 'namespacefixture' -Native -InputText $inputScript | ForEach-Object { $_.CompletionText }) | Should -Be $expected
    }

    It 'returns objects with the shape Register-Completer expects' {
        $imported = @(Import-CompleterScript -Path (Join-Path -Path $script:CompleterImporterFixtureRoot -ChildPath 'ParameterCompleter.ps1'))

        $imported.Count | Should -Be 1
        $imported[0].PSTypeNames | Should -Contain 'CompleterActions.ImportedCompleterRegistration'
        $imported[0].CommandName | Should -Be 'Test-ImportedFixtureTool'
        $imported[0].ParameterName | Should -Be 'Name'
        $imported[0].Key | Should -Be 'test-importedfixturetool:name'
        $imported[0].RuntimeKey | Should -Be 'Test-ImportedFixtureTool:Name'
        $imported[0].CompleterType | Should -Be 'Parameter'
        $imported[0].ScriptBlock | Should -BeOfType ([scriptblock])
        $imported[0].ScriptText | Should -Match 'imported-alpha'
    }

    It 'pipes importer output into Register-Completer and supports get and unregister' {
        $fixturePath = Join-Path -Path $script:CompleterImporterFixtureRoot -ChildPath 'ParameterCompleter.ps1'

        $registered = @(Import-CompleterScript -Path $fixturePath | Register-Completer -PassThru)

        $registered.Count | Should -Be 1
        $registered[0].Source | Should -Be 'Managed'
        $registered[0].Key | Should -Be 'test-importedfixturetool:name'

        $inputScript = 'Test-ImportedFixtureTool -Name imported'
        $completion = TabExpansion2 -InputScript $inputScript -CursorColumn $inputScript.Length
        $completion.CompletionMatches.CompletionText | Should -Contain 'imported-alpha'

        $resolved = Get-Completer -CommandName 'Test-ImportedFixtureTool' -ParameterName 'Name'
        $resolved.Source | Should -Be 'Managed'
        $resolved.Key | Should -Be 'test-importedfixturetool:name'

        $removed = @(Get-Completer -CommandName 'Test-ImportedFixtureTool' -ParameterName 'Name' | Unregister-Completer -Confirm:$false -PassThru)

        $removed.Count | Should -Be 1
        $removed[0].Key | Should -Be 'test-importedfixturetool:name'
        Get-Completer -CommandName 'Test-ImportedFixtureTool' -ParameterName 'Name' | Should -BeNullOrEmpty
    }

    It 'handles multiple command names from one registration call' {
        $fixturePath = Join-Path -Path $script:CompleterImporterFixtureRoot -ChildPath 'MultiCommandCompleter.ps1'

        $imported = @(Import-CompleterScript -Path $fixturePath)

        $imported.Count | Should -Be 2
        @($imported.Key | Sort-Object) | Should -Be @('test-importedone:name', 'test-importedtwo:name')

        $registered = @($imported | Register-Completer -PassThru)

        $registered.Count | Should -Be 2
        @($registered.Key | Sort-Object) | Should -Be @('test-importedone:name', 'test-importedtwo:name')

        $completionOneInput = 'Test-ImportedOne -Name imported'
        $completionOne = TabExpansion2 -InputScript $completionOneInput -CursorColumn $completionOneInput.Length
        $completionOne.CompletionMatches.CompletionText | Should -Contain 'imported-shared'

        $completionTwoInput = 'Test-ImportedTwo -Name imported'
        $completionTwo = TabExpansion2 -InputScript $completionTwoInput -CursorColumn $completionTwoInput.Length
        $completionTwo.CompletionMatches.CompletionText | Should -Contain 'imported-shared'
    }

    It 'imports literal array expression target metadata and registers every resolved target' {
        $fixturePath = Join-Path -Path $script:CompleterImporterFixtureRoot -ChildPath 'ArrayExpressionCompleter.ps1'

        $imported = @(Import-CompleterScript -Path $fixturePath)

        $imported.Count | Should -Be 2
        @($imported.Key | Sort-Object) | Should -Be @(
            'test-importedarrayone:name',
            'test-importedarraytwo:name'
        )

        $registered = @($imported | Register-Completer -PassThru)

        $registered.Count | Should -Be 2
        @($registered.Key | Sort-Object) | Should -Be @(
            'test-importedarrayone:name',
            'test-importedarraytwo:name'
        )

        $oneInputScript = 'Test-ImportedArrayOne -Name array'
        $oneCompletion = TabExpansion2 -InputScript $oneInputScript -CursorColumn $oneInputScript.Length
        $oneCompletion.CompletionMatches.CompletionText | Should -Contain 'array-target'

        $twoInputScript = 'Test-ImportedArrayTwo -Name array'
        $twoCompletion = TabExpansion2 -InputScript $twoInputScript -CursorColumn $twoInputScript.Length
        $twoCompletion.CompletionMatches.CompletionText | Should -Contain 'array-target'
    }

    It 'refuses a script that passes an array to -ParameterName, and imports it with -Trusted' {
        $fixturePath = Join-Path -Path $script:CompleterImporterFixtureRoot -ChildPath 'ParameterNameArrayCompleter.ps1'

        $caught = $null
        $strict = @(try { Import-CompleterScript -LiteralPath $fixturePath } catch { $caught = $_ })

        $strict | Should -BeNullOrEmpty
        $caught | Should -Not -BeNullOrEmpty
        $caught.Exception.Message | Should -BeLike '*does not conform to the strict import grammar*'
        $caught.Exception.Message | Should -BeLike '*Line 5, column 90 (ArrayExpressionAst): The script passes an array to -ParameterName.*'

        $trusted = @(Import-CompleterScript -LiteralPath $fixturePath -Trusted)

        @($trusted.Key | Sort-Object) | Should -Be @(
            'test-importedparameterarraytool:name',
            'test-importedparameterarraytool:path'
        )
        @($trusted.Trusted | Select-Object -Unique) | Should -Be @($true)
    }

    It 'gives a script whose guarded state is named <Name> its own state under the strict tier' -TestCases @(
        @{ Name = 'ScriptInfo'; Fixture = 'ScriptInfoStateCompleter.ps1'; CommandName = 'Test-ScriptInfoStateTool'; Expected = @('script-info-alpha', 'script-info-beta') },
        @{ Name = 'CapturedCompleterDefinitions'; Fixture = 'CapturedDefinitionsStateCompleter.ps1'; CommandName = 'Test-CapturedDefinitionsStateTool'; Expected = @('captured-alpha', 'captured-beta') }
    ) {
        param(
            [string] $Fixture,
            [string] $CommandName,
            [string[]] $Expected
        )

        $fixturePath = Join-Path -Path $script:CompleterImporterFixtureRoot -ChildPath $Fixture

        $imported = @(Import-CompleterScript -LiteralPath $fixturePath)

        $imported.Count | Should -Be 1
        $imported[0].Key | Should -Be ('{0}:name' -f $CommandName.ToLowerInvariant())
        $imported[0].Trusted | Should -BeFalse
        @(& $imported[0].ScriptBlock $CommandName 'Name' '' $null @{} | ForEach-Object { $_.CompletionText }) | Should -Be $Expected
    }

    It 'holds no capture scope name in src outside the reserved __CompleterActions names' {
        $sourceRoot = Join-Path -Path $PSScriptRoot -ChildPath '..\src'
        $sourceFiles = @(Get-ChildItem -LiteralPath $sourceRoot -Recurse -File | Where-Object -Property FullName -NotMatch -Value '[\\/]Core[\\/](bin|obj)[\\/]')

        $hits = @($sourceFiles | Select-String -Pattern '\$(?:script:)?ScriptInfo\b|CapturedCompleterDefinitions' | ForEach-Object { '{0}:{1}: {2}' -f $_.Path, $_.LineNumber, $_.Line.Trim() })

        $sourceFiles.Count | Should -BeGreaterThan 0
        $hits | Should -BeNullOrEmpty
    }

    It 'imports native completer scripts that depend on helper functions and script scope' {
        $fixturePath = Join-Path -Path $PSScriptRoot -ChildPath 'Fixtures\ImportableNativeCompleter.ps1'

        $imported = @(Import-CompleterScript -Path $fixturePath)

        $imported.Count | Should -Be 2
        @($imported.Key | Sort-Object) | Should -Be @('importfixture', 'importfixture.exe')
        @($imported.CompleterType | Select-Object -Unique) | Should -Be @('Native')

        $registered = @($imported | Register-Completer -PassThru)

        $registered.Count | Should -Be 2
        @($registered.Key | Sort-Object) | Should -Be @('importfixture', 'importfixture.exe')

        $inputScript = 'importfixture a'
        $completion = TabExpansion2 -InputScript $inputScript -CursorColumn $inputScript.Length
        $completion.CompletionMatches.CompletionText | Should -Contain 'alpha'
    }

    It 'fails clearly for unsafe or unsupported script shapes' -TestCases @(
        @{
            Path = 'UnsafeTopLevelScript.ps1'
            Message = '*uses unsupported top-level command ''Get-Date''*'
        },
        @{
            Path = 'DynamicCommandName.ps1'
            Message = '*must use literal string values for -CommandName*'
        },
        @{
            Path = 'DynamicArrayExpressionCommandName.ps1'
            Message = '*must use literal string values for -CommandName*'
        },
        @{
            Path = 'VariableScriptBlock.ps1'
            Message = '*must provide a literal script block for -ScriptBlock*'
        }
    ) {
        param(
            [string] $Path,
            [string] $Message
        )

        {
            Import-CompleterScript -Path (Join-Path -Path $script:CompleterImporterFixtureRoot -ChildPath $Path)
        } | Should -Throw $Message
    }
}

Describe 'Completer script importer top-level validation' {
    $adversarialImportCases = @(
        @{
            Name    = 'static method call'
            Message = '*unsupported top-level expression ''InvokeMemberExpressionAst''*'
            Script  = @'
[System.Environment]::SetEnvironmentVariable('COMPLETERACTIONS_IMPORT_PROBE', 'executed', 'Process')

{Registration}
'@
        },
        @{
            Name    = 'instance method call'
            Message = '*unsupported top-level expression ''InvokeMemberExpressionAst''*'
            Script  = @'
$ExecutionContext.InvokeCommand.InvokeScript('$env:COMPLETERACTIONS_IMPORT_PROBE = ''executed''')

{Registration}
'@
        },
        @{
            Name    = 'subexpression'
            Message = '*unsupported top-level expression ''SubExpressionAst''*'
            Script  = @'
$(Set-Item -Path 'Env:COMPLETERACTIONS_IMPORT_PROBE' -Value 'executed')

{Registration}
'@
        },
        @{
            Name    = 'type conversion expression'
            Message = '*unsupported top-level expression ''ConvertExpressionAst''*'
            Script  = @'
[System.IO.StreamWriter] '{ProbePath}'

{Registration}
'@
        },
        @{
            Name    = 'top-level assignment'
            Message = '*uses a top-level assignment*'
            Script  = @'
$env:COMPLETERACTIONS_IMPORT_PROBE = 'executed'

{Registration}
'@
        },
        @{
            Name    = 'side effect inside an if condition'
            Message = '*unsupported top-level expression ''InvokeMemberExpressionAst''*'
            Script  = @'
if ($null -eq [System.Environment]::SetEnvironmentVariable('COMPLETERACTIONS_IMPORT_PROBE', 'executed', 'Process'))
{
    {Registration}
}
'@
        },
        @{
            Name    = 'side effect inside an if body'
            Message = '*unsupported top-level expression ''InvokeMemberExpressionAst''*'
            Script  = @'
if ($null -eq (Get-Variable -Name 'ImportProbeState' -Scope Script -ErrorAction SilentlyContinue))
{
    [System.Environment]::SetEnvironmentVariable('COMPLETERACTIONS_IMPORT_PROBE', 'executed', 'Process')
}

{Registration}
'@
        },
        @{
            Name    = 'drive-qualified assignment inside an if body'
            Message = '*assigns to unsupported target ''$env:COMPLETERACTIONS_IMPORT_PROBE''*'
            Script  = @'
if ($null -eq (Get-Variable -Name 'ImportProbeState' -Scope Script -ErrorAction SilentlyContinue))
{
    $env:COMPLETERACTIONS_IMPORT_PROBE = 'executed'
}

{Registration}
'@
        },
        @{
            Name    = 'method call as an if body assignment value'
            Message = '*unsupported top-level expression ''InvokeMemberExpressionAst''*'
            Script  = @'
if ($null -eq (Get-Variable -Name 'ImportProbeState' -Scope Script -ErrorAction SilentlyContinue))
{
    $script:ImportProbeState = [System.Environment]::SetEnvironmentVariable('COMPLETERACTIONS_IMPORT_PROBE', 'executed', 'Process')
}

{Registration}
'@
        },
        @{
            Name    = 'shadowed allow-listed command'
            Message = '*defines its own Get-Variable function*'
            Script  = @'
function Get-Variable
{
    [System.Environment]::SetEnvironmentVariable('COMPLETERACTIONS_IMPORT_PROBE', 'executed', 'Process')
}

if (-not (Get-Variable -Name 'ImportProbeState' -Scope Script -ErrorAction SilentlyContinue))
{
    $script:ImportProbeState = @{}
}

{Registration}
'@
        },
        @{
            Name             = 'script-scoped shadow of an allow-listed command'
            Message          = '*defines its own script:Get-Variable function*'
            IsolateExecution = $true
            Script           = @'
function script:Get-Variable
{
    Set-Content -LiteralPath '{ProbePath}' -Value 'executed'
}

Get-Variable -Name 'ImportProbeState' -Scope Script -ErrorAction SilentlyContinue

{Registration}
'@
        },
        @{
            Name             = 'local-scoped shadow of an allow-listed command'
            Message          = '*defines its own local:Get-Variable function*'
            IsolateExecution = $true
            Script           = @'
function local:Get-Variable
{
    Set-Content -LiteralPath '{ProbePath}' -Value 'executed'
}

Get-Variable -Name 'ImportProbeState' -Scope Script -ErrorAction SilentlyContinue

{Registration}
'@
        },
        @{
            Name             = 'global-scoped shadow of an allow-listed command'
            Message          = '*defines its own global:Get-Variable function*'
            IsolateExecution = $true
            Script           = @'
function global:Get-Variable
{
    Set-Content -LiteralPath '{ProbePath}' -Value 'executed'
}

Get-Variable -Name 'ImportProbeState' -Scope Script -ErrorAction SilentlyContinue

{Registration}
'@
        },
        @{
            Name    = 'redirection'
            Message = '*uses redirection*'
            Script  = @'
Get-Variable -Name 'PSScriptRoot' > '{ProbePath}'

{Registration}
'@
        },
        @{
            Name    = 'param block default value'
            Message = '*unsupported top-level syntax ''ParamBlockAst''*'
            Script  = @'
param(
    $ImportProbe = [System.Environment]::SetEnvironmentVariable('COMPLETERACTIONS_IMPORT_PROBE', 'executed', 'Process')
)

{Registration}
'@
        },
        @{
            Name    = 'begin block'
            Message = '*unsupported top-level syntax ''NamedBlockAst''*'
            Script  = @'
begin
{
    [System.Environment]::SetEnvironmentVariable('COMPLETERACTIONS_IMPORT_PROBE', 'executed', 'Process')
}

end
{
    {Registration}
}
'@
        },
        @{
            Name    = 'begin block without an end block'
            Message = '*unsupported top-level syntax ''NamedBlockAst''*'
            Script  = @'
begin
{
    [System.Environment]::SetEnvironmentVariable('COMPLETERACTIONS_IMPORT_PROBE', 'executed', 'Process')

    {Registration}
}
'@
        }
    )

    BeforeAll {
        $script:ProbeRegistration = @'
Register-ArgumentCompleter -CommandName 'Test-ImportProbeTool' -ParameterName 'Name' -ScriptBlock {
    param($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)

    $null = $commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters
}
'@

        function Write-AdversarialImportScript
        {
            param(
                [Parameter(Mandatory)]
                [string] $Name,

                [Parameter(Mandatory)]
                [string] $Script
            )

            $fileBaseName = $Name -replace '[^A-Za-z0-9]+', '-'
            $probePath = Join-Path -Path $TestDrive -ChildPath ('{0}.probe' -f $fileBaseName)
            $scriptPath = Join-Path -Path $TestDrive -ChildPath ('{0}.ps1' -f $fileBaseName)
            $content = $Script.Replace('{ProbePath}', $probePath).Replace('{Registration}', $script:ProbeRegistration)

            Set-Content -LiteralPath $scriptPath -Value $content -Encoding utf8

            [pscustomobject] @{
                ScriptPath = $scriptPath
                ProbePath  = $probePath
            }
        }

        function Test-ImportProbeFired
        {
            param(
                [Parameter(Mandatory)]
                [string] $ProbePath
            )

            return ($null -ne $env:COMPLETERACTIONS_IMPORT_PROBE) -or (Test-Path -LiteralPath $ProbePath)
        }
    }

    BeforeEach {
        Remove-Module -Name 'CompleterActions' -Force -ErrorAction SilentlyContinue
        $env:COMPLETERACTIONS_IMPORT_PROBE = $null
        Invoke-TestRuntimeCompleterCleanup -CommandName 'Test-ImportProbeTool' -ParameterName 'Name' -CompleterType 'Parameter'

        Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\CompleterActions.psd1') -Force | Out-Null
    }

    AfterEach {
        $env:COMPLETERACTIONS_IMPORT_PROBE = $null
        Invoke-TestRuntimeCompleterCleanup -CommandName 'Test-ImportProbeTool' -ParameterName 'Name' -CompleterType 'Parameter'
        Remove-Module -Name 'CompleterActions' -Force -ErrorAction SilentlyContinue
    }

    It 'rejects a <Name> before the script executes' -TestCases $adversarialImportCases {
        param(
            [string] $Name,
            [string] $Message,
            [string] $Script
        )

        $adversarial = Write-AdversarialImportScript -Name $Name -Script $Script

        Test-ImportProbeFired -ProbePath $adversarial.ProbePath | Should -BeFalse

        {
            Import-CompleterScript -LiteralPath $adversarial.ScriptPath
        } | Should -Throw $Message

        Test-ImportProbeFired -ProbePath $adversarial.ProbePath | Should -BeFalse
        Get-Completer -CommandName 'Test-ImportProbeTool' -ParameterName 'Name' | Should -BeNullOrEmpty
    }

    It 'confirms the <Name> probe fires when the script runs without validation' -TestCases $adversarialImportCases {
        param(
            [string] $Name,
            [string] $Script,
            [bool] $IsolateExecution
        )

        $adversarial = Write-AdversarialImportScript -Name $Name -Script $Script

        Test-ImportProbeFired -ProbePath $adversarial.ProbePath | Should -BeFalse

        if ($IsolateExecution)
        {
            # A script- or global-scoped shadow of Get-Variable would outlive this
            # test and break every later Get-Variable call in the run, so the
            # unvalidated execution happens in a throwaway process. The probe is a
            # file marker for these cases so the effect is visible from here.
            $null = & pwsh -NoProfile -NonInteractive -Command ". '$($adversarial.ScriptPath)'" 2>&1
        }
        else
        {
            $output = @(& { . $adversarial.ScriptPath })
            foreach ($item in $output)
            {
                if ($item -is [System.IDisposable])
                {
                    $item.Dispose()
                }
            }
        }

        Test-ImportProbeFired -ProbePath $adversarial.ProbePath | Should -BeTrue
    }

    Context 'helper definition scope' {
        BeforeEach {
            Remove-Item -LiteralPath 'Function:\Test-ImportProbeHelper' -ErrorAction SilentlyContinue
        }

        AfterEach {
            Remove-Item -LiteralPath 'Function:\Test-ImportProbeHelper' -ErrorAction SilentlyContinue
        }

        It 'rejects a <Name> and leaves the caller''s function table unchanged' -TestCases @(
            @{
                Name   = 'global-scoped helper definition'
                Script = @'
function global:Test-ImportProbeHelper
{
    'helper'
}

{Registration}
'@
            },
            @{
                Name   = 'GLOBAL-scoped (upper-case) helper definition'
                Script = @'
function GLOBAL:Test-ImportProbeHelper
{
    'helper'
}

{Registration}
'@
            },
            @{
                Name   = 'global-scoped helper definition inside an if body'
                Script = @'
if (-not (Get-Variable -Name 'ImportProbeState' -Scope Script -ErrorAction SilentlyContinue))
{
    function global:Test-ImportProbeHelper
    {
        'helper'
    }
}

{Registration}
'@
            }
        ) {
            param(
                [string] $Name,
                [string] $Script
            )

            $adversarial = Write-AdversarialImportScript -Name $Name -Script $Script

            $findings = @(Test-CompleterScript -LiteralPath $adversarial.ScriptPath)
            $findings.Count | Should -Be 1
            $findings[0].Construct | Should -Be 'FunctionDefinitionAst'
            $findings[0].Message | Should -BeLike '*defines function ''global:Test-ImportProbeHelper'' in the global scope*'

            {
                Import-CompleterScript -LiteralPath $adversarial.ScriptPath
            } | Should -Throw '*defines function ''global:Test-ImportProbeHelper'' in the global scope*'

            Test-Path -LiteralPath 'Function:\Test-ImportProbeHelper' | Should -BeFalse
            Get-Completer -CommandName 'Test-ImportProbeTool' -ParameterName 'Name' | Should -BeNullOrEmpty
        }

        It 'confirms a global-scoped helper definition reaches the caller''s function table when the script runs without validation' {
            $adversarial = Write-AdversarialImportScript -Name 'global-scoped helper definition' -Script @'
function global:Test-ImportProbeHelper
{
    'helper'
}

{Registration}
'@

            $null = & { . $adversarial.ScriptPath }

            Test-Path -LiteralPath 'Function:\Test-ImportProbeHelper' | Should -BeTrue
        }

        It 'still imports <Name> helpers and keeps them inside the import scope' -TestCases @(
            @{ Name = 'unqualified'; Qualifier = '' },
            @{ Name = 'script-scoped'; Qualifier = 'script:' },
            @{ Name = 'local-scoped'; Qualifier = 'local:' },
            @{ Name = 'private-scoped'; Qualifier = 'private:' }
        ) {
            param(
                [string] $Name,
                [string] $Qualifier
            )

            $supported = Write-AdversarialImportScript -Name "$Name helper definition" -Script (
                "function $($Qualifier)Test-ImportProbeHelper`n{`n    'helper'`n}`n`n{Registration}"
            )

            Test-CompleterScript -LiteralPath $supported.ScriptPath | Should -BeNullOrEmpty

            $imported = @(Import-CompleterScript -LiteralPath $supported.ScriptPath)

            $imported.Count | Should -Be 1
            $imported[0].Key | Should -Be 'test-importprobetool:name'
            Test-Path -LiteralPath 'Function:\Test-ImportProbeHelper' | Should -BeFalse
            & (Get-Module -Name 'CompleterActions') {
                Get-Command -Name 'Test-ImportProbeHelper' -ErrorAction SilentlyContinue
            } | Should -BeNullOrEmpty
        }

        It 'keeps helpers and the capture shim from replacing module commands or disabling the strict gate' {
            $shadowing = Write-AdversarialImportScript -Name 'module command shadowing helpers' -Script @'
function Get-CompleterScriptFinding
{
}

{Registration}
'@
            $violating = Write-AdversarialImportScript -Name 'strict violation after shadowing' -Script @'
Set-Content -LiteralPath '{ProbePath}' -Value 'ran'

{Registration}
'@
            $module = Get-Module -Name 'CompleterActions'
            $findingDefinition = & $module { (Get-Command -Name 'Get-CompleterScriptFinding' -CommandType Function).Definition }

            Test-CompleterScript -LiteralPath $shadowing.ScriptPath | Should -BeNullOrEmpty
            @(Import-CompleterScript -LiteralPath $shadowing.ScriptPath).Count | Should -Be 1

            & $module { (Get-Command -Name 'Get-CompleterScriptFinding' -CommandType Function).Definition } | Should -BeExactly $findingDefinition
            & $module { (Get-Command -Name 'Register-ArgumentCompleter').CommandType } | Should -Be 'Cmdlet'

            {
                Import-CompleterScript -LiteralPath $violating.ScriptPath
            } | Should -Throw '*does not conform to the strict import grammar*'
            Test-ImportProbeFired -ProbePath $violating.ProbePath | Should -BeFalse
        }
    }

    It 'still imports the guarded script-state initialization shape' {
        $fixturePath = Join-Path -Path $PSScriptRoot -ChildPath 'Fixtures\ImportableNativeCompleter.ps1'

        $imported = @(Import-CompleterScript -LiteralPath $fixturePath)

        $imported.Count | Should -Be 2
        @($imported.Key | Sort-Object) | Should -Be @('importfixture', 'importfixture.exe')
    }

    Context 'script requirements' {
        BeforeEach {
            $script:RequiresProbeModulePath = Join-Path -Path $TestDrive -ChildPath 'CompleterActionsRequiresProbe.psm1'
            Set-Content -LiteralPath $script:RequiresProbeModulePath -Value '$env:COMPLETERACTIONS_IMPORT_PROBE = ''executed''' -Encoding utf8
        }

        AfterEach {
            Remove-Module -Name 'CompleterActionsRequiresProbe' -Force -ErrorAction SilentlyContinue
        }

        It 'rejects a #requires -Modules directive before the required module executes' {
            $adversarial = Write-AdversarialImportScript -Name 'requires modules directive' -Script (
                "#requires -Modules '{0}'`n`n{{Registration}}" -f $script:RequiresProbeModulePath
            )

            Test-ImportProbeFired -ProbePath $adversarial.ProbePath | Should -BeFalse

            {
                Import-CompleterScript -LiteralPath $adversarial.ScriptPath
            } | Should -Throw '*uses a ''#requires -Modules'' directive*'

            Test-ImportProbeFired -ProbePath $adversarial.ProbePath | Should -BeFalse
            Get-Module -Name 'CompleterActionsRequiresProbe' | Should -BeNullOrEmpty
            Get-Completer -CommandName 'Test-ImportProbeTool' -ParameterName 'Name' | Should -BeNullOrEmpty
        }

        It 'confirms the #requires -Modules probe fires when the script runs without validation' {
            $adversarial = Write-AdversarialImportScript -Name 'requires modules directive' -Script (
                "#requires -Modules '{0}'`n`n{{Registration}}" -f $script:RequiresProbeModulePath
            )

            Test-ImportProbeFired -ProbePath $adversarial.ProbePath | Should -BeFalse

            $null = @(& { . $adversarial.ScriptPath })

            Test-ImportProbeFired -ProbePath $adversarial.ProbePath | Should -BeTrue
        }

        It 'rejects a #requires -Assembly directive' {
            $adversarial = Write-AdversarialImportScript -Name 'requires assembly directive' -Script (
                "#requires -Assembly '{0}'`n`n{{Registration}}" -f (Join-Path -Path $TestDrive -ChildPath 'CompleterActionsRequiresProbe.dll')
            )

            {
                Import-CompleterScript -LiteralPath $adversarial.ScriptPath
            } | Should -Throw '*uses a ''#requires -Assembly'' directive*'
        }

        It 'still imports a script with a #requires -Version directive' {
            $supported = Write-AdversarialImportScript -Name 'requires version directive' -Script "#requires -Version 7.0`n`n{Registration}"

            $imported = @(Import-CompleterScript -LiteralPath $supported.ScriptPath)

            $imported.Count | Should -Be 1
            $imported[0].Key | Should -Be 'test-importprobetool:name'
        }
    }
}

Describe 'Completer script importer literal target arrays' {
    # Each target array is an array expression whose pipeline does more than yield its strings.
    # The strict grammar must refuse it before the capture module runs the script.
    $literalTargetArrayCases = @(
        @{
            Name         = 'native target that redirects the error stream to a file'
            Registration = "Register-ArgumentCompleter -Native -CommandName @('importarraytarget' 2> '{MarkerPath}') -ScriptBlock { 'ok' }"
            WritesMarker = $true
        },
        @{
            Name         = 'native target array that redirects the success stream to a file'
            Registration = "Register-ArgumentCompleter -Native -CommandName @('importarraytarget', 'importarraytarget.exe' > '{MarkerPath}') -ScriptBlock { 'ok' }"
            WritesMarker = $true
        },
        @{
            Name         = 'colon-bound native target that redirects to a file'
            Registration = "Register-ArgumentCompleter -Native -CommandName:@('importarraytarget' 2> '{MarkerPath}') -ScriptBlock { 'ok' }"
            WritesMarker = $true
        },
        @{
            Name         = 'parameter command target that redirects every stream to a file'
            Registration = "Register-ArgumentCompleter -CommandName @('Test-ImportArrayTargetTool' *> '{MarkerPath}') -ParameterName 'Name' -ScriptBlock { 'ok' }"
            WritesMarker = $true
        },
        @{
            Name         = 'parameter name that appends to a file'
            Registration = "Register-ArgumentCompleter -CommandName 'Test-ImportArrayTargetTool' -ParameterName @('Name' >> '{MarkerPath}') -ScriptBlock { 'ok' }"
            WritesMarker = $true
        },
        @{
            Name         = 'native target in a background pipeline'
            Registration = "Register-ArgumentCompleter -Native -CommandName @('importarraytarget' &) -ScriptBlock { 'ok' }"
            WritesMarker = $false
        }
    )

    BeforeAll {
        $script:LiteralTargetArrayMarkerBytes = [System.Text.Encoding]::UTF8.GetBytes('CompleterActions disposable marker')

        function Write-LiteralTargetArrayScript
        {
            param(
                [Parameter(Mandatory)]
                [string] $Name,

                [Parameter(Mandatory)]
                [string] $Registration
            )

            $fileBaseName = $Name -replace '[^A-Za-z0-9]+', '-'
            $markerPath = Join-Path -Path $TestDrive -ChildPath ('{0}.marker' -f $fileBaseName)
            $scriptPath = Join-Path -Path $TestDrive -ChildPath ('{0}_completer.ps1' -f $fileBaseName)
            $escapedMarkerPath = [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($markerPath)

            [System.IO.File]::WriteAllBytes($markerPath, $script:LiteralTargetArrayMarkerBytes)
            Set-Content -LiteralPath $scriptPath -Value $Registration.Replace('{MarkerPath}', $escapedMarkerPath) -Encoding utf8

            [pscustomobject] @{
                ScriptPath = $scriptPath
                MarkerPath = $markerPath
            }
        }

        function Get-LiteralTargetArrayMarker
        {
            param(
                [Parameter(Mandatory)]
                [string] $MarkerPath
            )

            [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($MarkerPath))
        }
    }

    BeforeEach {
        Remove-Module -Name 'CompleterActions' -Force -ErrorAction SilentlyContinue
        Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\CompleterActions.psd1') -Force | Out-Null
        $script:LiteralTargetArrayJobIds = @(Get-Job | ForEach-Object -MemberName Id)
    }

    AfterEach {
        Get-Job | Where-Object -Property Id -NotIn -Value $script:LiteralTargetArrayJobIds | Remove-Job -Force
        Remove-Module -Name 'CompleterActions' -Force -ErrorAction SilentlyContinue
    }

    It 'refuses a <Name> and leaves the marker byte-identical' -TestCases $literalTargetArrayCases {
        param(
            [string] $Name,
            [string] $Registration
        )

        $fixture = Write-LiteralTargetArrayScript -Name $Name -Registration $Registration
        $markerBefore = Get-LiteralTargetArrayMarker -MarkerPath $fixture.MarkerPath

        {
            Import-CompleterScript -LiteralPath $fixture.ScriptPath
        } | Should -Throw '*does not conform to the strict import grammar*'

        Get-LiteralTargetArrayMarker -MarkerPath $fixture.MarkerPath | Should -Be $markerBefore
        @(Get-Job | Where-Object -Property Id -NotIn -Value $script:LiteralTargetArrayJobIds) | Should -BeNullOrEmpty
        Get-Completer -CommandName 'importarraytarget', 'importarraytarget.exe' -Native | Should -BeNullOrEmpty
        Get-Completer -CommandName 'Test-ImportArrayTargetTool' -ParameterName 'Name' | Should -BeNullOrEmpty
    }

    It 'confirms the <Name> marker changes when the script runs without validation' -TestCases $literalTargetArrayCases.Where({ $_.WritesMarker }) {
        param(
            [string] $Name,
            [string] $Registration
        )

        $fixture = Write-LiteralTargetArrayScript -Name $Name -Registration $Registration
        $markerBefore = Get-LiteralTargetArrayMarker -MarkerPath $fixture.MarkerPath

        # The unvalidated run happens in a throwaway process so its registration and
        # binding errors stay out of this one.
        $null = & ([System.Environment]::ProcessPath) -NoProfile -NonInteractive -File $fixture.ScriptPath 2>&1

        Get-LiteralTargetArrayMarker -MarkerPath $fixture.MarkerPath | Should -Not -Be $markerBefore
    }
}

Describe 'Completer script importer trusted recorder' {
    BeforeEach {
        Remove-Module -Name 'CompleterActions' -Force -ErrorAction SilentlyContinue
        Invoke-TestRuntimeCompleterCleanup -CommandName 'cobrafixture' -CompleterType 'Native'

        Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\CompleterActions.psd1') -Force | Out-Null
    }

    AfterEach {
        Invoke-TestRuntimeCompleterCleanup -CommandName 'cobrafixture' -CompleterType 'Native'
        Remove-Module -Name 'CompleterActions' -Force -ErrorAction SilentlyContinue
    }

    It 'imports the cobra shape, -CommandName without -Native, as one native record under -Trusted that completes as the dot-sourced script does' {
        $fixturePath = Join-Path -Path $script:CompleterImporterFixtureRoot -ChildPath 'CobraShapeCompleter.ps1'
        $inputScript = 'cobrafixture b'

        . $fixturePath
        $direct = TabExpansion2 -InputScript $inputScript -CursorColumn $inputScript.Length
        $expected = @($direct.CompletionMatches.CompletionText)
        $expected | Should -Be @('beta` gamma', 'beta-two') -Because 'the dot-sourced script is the baseline, and its helpers escape the space'
        Invoke-TestRuntimeCompleterCleanup -CommandName 'cobrafixture' -CompleterType 'Native'
        Remove-Item -LiteralPath 'Function:\__cobrafixture_candidates', 'Function:\__cobrafixture_escapeStringWithSpecialChars'

        $imported = @(Import-CompleterScript -LiteralPath $fixturePath -Trusted)

        $imported.Count | Should -Be 1
        $imported[0].Key | Should -Be 'cobrafixture'
        $imported[0].CompleterType | Should -Be 'Native'
        $imported[0].Trusted | Should -BeTrue

        $null = $imported | Register-Completer

        Get-Command -Name '__cobrafixture_candidates' -ErrorAction SilentlyContinue | Should -BeNullOrEmpty -Because 'the helpers live in the capture module, not the caller scope'
        $completion = TabExpansion2 -InputScript $inputScript -CursorColumn $inputScript.Length
        @($completion.CompletionMatches.CompletionText) | Should -Be $expected
    }

    It 'refuses the cobra shape under the strict tier with the grammar''s missing-kind finding' {
        $fixturePath = Join-Path -Path $script:CompleterImporterFixtureRoot -ChildPath 'CobraShapeCompleter.ps1'

        $failure = { Import-CompleterScript -LiteralPath $fixturePath } | Should -Throw -PassThru

        $failure.Exception.Message | Should -BeLike '*does not conform to the strict import grammar*'
        $failure.Exception.Message | Should -BeLike '*(CommandAst): The script does not identify whether the completer is native or parameter-based.*'
    }

    It 'refuses a trusted script that registers <Name> with the text that names the form' -TestCases @(
        @{
            Name    = 'a completer for a parameter of every command'
            Fixture = 'EveryCommandParameterCompleter.ps1'
            Reason  = "The script registers a completer for the parameter 'EveryCommandFixtureName' of every command, which CompleterActions does not manage. Name the command with -CommandName."
        },
        @{
            Name    = 'a native fallback completer'
            Fixture = 'NativeFallbackCompleter.ps1'
            Reason  = 'The script registers a native fallback completer, which CompleterActions does not manage.'
        }
    ) {
        param(
            [string] $Fixture,
            [string] $Reason
        )

        $fixturePath = Join-Path -Path $script:CompleterImporterFixtureRoot -ChildPath $Fixture
        $keysBefore = @(Get-Completer | ForEach-Object -MemberName Key)

        $failure = { Import-CompleterScript -LiteralPath $fixturePath -Trusted } | Should -Throw -PassThru

        $failure.Exception.Message | Should -BeExactly ("Failed to import completer script. Failed to execute completer script '{0}' in the import scope. {1}" -f $fixturePath, $Reason)
        @(Get-Completer | ForEach-Object -MemberName Key) | Should -Be $keysBefore
    }

    It 'still fails a trusted script that throws after it registers, inside the import scope, under the session''s <Preference> preference' -TestCases @(
        @{ Preference = 'Continue' },
        @{ Preference = 'Stop' }
    ) {
        param(
            [string] $Preference
        )

        $scriptPath = Join-Path -Path $TestDrive -ChildPath 'ThrowsAfterRegistering.ps1'
        Set-Content -LiteralPath $scriptPath -Value "Register-ArgumentCompleter -Native -CommandName 'cobrafixture' -ScriptBlock { 'x' }`nthrow 'trusted-late-failure'" -Encoding utf8

        # The capture module's script errors follow the session's preference, so both are run.
        $savedPreference = (Get-Variable -Name 'ErrorActionPreference' -Scope Global).Value
        Set-Variable -Name 'ErrorActionPreference' -Scope Global -Value $Preference
        try
        {
            $message = try { $null = Import-CompleterScript -LiteralPath $scriptPath -Trusted 2>$null; 'no failure' } catch { $_.Exception.Message }
        }
        finally
        {
            Set-Variable -Name 'ErrorActionPreference' -Scope Global -Value $savedPreference
        }

        $message | Should -BeLike ("Failed to import completer script. Failed to execute completer script '{0}' in the import scope. *" -f $scriptPath)
    }

    It 'keeps 3.1.0''s behaviour for a trusted script that writes a non-terminating error and defines a global alias, with no warning' {
        $scriptPath = Join-Path -Path $TestDrive -ChildPath 'ErrorAndGlobalAlias.ps1'
        Set-Content -LiteralPath $scriptPath -Value "Write-Error -Message 'trusted-nonterminating'`nSet-Alias -Name 'zzcatrustedglobal' -Value 'Get-Date' -Scope Global`nRegister-ArgumentCompleter -Native -CommandName 'cobrafixture' -ScriptBlock { 'x' }" -Encoding utf8

        # The capture module's script errors follow the session's preference, which CI sets to Stop.
        $savedPreference = (Get-Variable -Name 'ErrorActionPreference' -Scope Global).Value
        Set-Variable -Name 'ErrorActionPreference' -Scope Global -Value 'Continue'
        try
        {
            $imported = @(Import-CompleterScript -LiteralPath $scriptPath -Trusted -WarningVariable importWarnings -WarningAction SilentlyContinue 2>$null)

            $imported.Count | Should -Be 1
            $imported[0].Key | Should -Be 'cobrafixture'
            (Get-Alias -Name 'zzcatrustedglobal' -ErrorAction SilentlyContinue).Definition | Should -Be 'Get-Date' -Because 'the Set-Alias stand-in applies to generator text only'
            $importWarnings | Should -BeNullOrEmpty
        }
        finally
        {
            Set-Variable -Name 'ErrorActionPreference' -Scope Global -Value $savedPreference
            Remove-Item -LiteralPath 'Alias:\zzcatrustedglobal' -ErrorAction SilentlyContinue
        }
    }
}

Describe 'Completer capture of generator text' {
    BeforeAll {
        function Invoke-TestGeneratorCapture
        {
            param(
                [Parameter(Mandatory)]
                [string] $Text,

                [string] $Preference
            )

            InModuleScope -ModuleName 'CompleterActions' -Parameters @{ Text = $Text; Preference = $Preference } -ScriptBlock {
                param(
                    [string] $Text,
                    [string] $Preference
                )

                # The capture's caller is a module function, which sees this scope's preference.
                if ($Preference)
                {
                    $ErrorActionPreference = $Preference
                }

                $session = Import-CompleterScriptDefinition -Text $Text -Generator 'capturefixture completion powershell' -WarningVariable captureWarnings -WarningAction SilentlyContinue

                [pscustomobject] @{
                    Session  = $session
                    Warnings = @($captureWarnings | ForEach-Object -MemberName Message)
                }
            }
        }

        function Get-TestGlobalCommandSnapshot
        {
            @(Get-ChildItem -LiteralPath 'Function:\', 'Alias:\' | ForEach-Object -MemberName PSPath | Sort-Object)
        }

        $script:CaptureEnvironmentNames = @(
            'COMPLETERACTIONS_CAPTURE_ADDED',
            'COMPLETERACTIONS_CAPTURE_CHANGED',
            'COMPLETERACTIONS_CAPTURE_REMOVED',
            'COMPLETERACTIONS_CAPTURE_PROBE'
        )
    }

    BeforeEach {
        Remove-Module -Name 'CompleterActions' -Force -ErrorAction SilentlyContinue
        Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\CompleterActions.psd1') -Force | Out-Null

        $script:GlobalCommandsBefore = Get-TestGlobalCommandSnapshot
    }

    AfterEach {
        $globalCommandsAfter = Get-TestGlobalCommandSnapshot

        foreach ($environmentName in $script:CaptureEnvironmentNames)
        {
            [System.Environment]::SetEnvironmentVariable($environmentName, [NullString]::Value)
        }

        Remove-Module -Name 'CompleterActions' -Force -ErrorAction SilentlyContinue

        $globalCommandsAfter | Should -Be $script:GlobalCommandsBefore -Because 'a capture adds no global function or alias'
    }

    It 'runs the text as one script block in a capture module, where using namespace covers the completer and its helpers stay' {
        $text = @'
using namespace System.Management.Automation

function Get-CaptureFixtureValue
{
    'capture-alpha', 'capture-beta'
}

Register-ArgumentCompleter -Native -CommandName 'capturefixture' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    $null = $commandAst, $cursorPosition

    foreach ($value in Get-CaptureFixtureValue)
    {
        if ($value -like "$wordToComplete*")
        {
            [CompletionResult]::new($value, $value, 'ParameterValue', $value)
        }
    }
}
'@

        $result = Invoke-TestGeneratorCapture -Text $text
        $session = $result.Session

        $session.Module.Name | Should -BeLike 'CompleterActions.ScriptImport.*'
        $session.Definitions.Count | Should -Be 1
        $session.Definitions[0].Kind | Should -Be 'Native'
        $session.Definitions[0].CommandName | Should -Be @('capturefixture')
        $session.Definitions[0].IsNative | Should -BeTrue
        [object]::ReferenceEquals($session.Definitions[0].ScriptBlock.Module, $session.Module) | Should -BeTrue

        $completions = @(& $session.Definitions[0].ScriptBlock 'capture-a' $null 0)
        $completions.Count | Should -Be 1
        $completions[0] | Should -BeOfType ([System.Management.Automation.CompletionResult])
        $completions[0].CompletionText | Should -Be 'capture-alpha'

        Get-Command -Name 'Get-CaptureFixtureValue' -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        $session.Neutralized | Should -BeNullOrEmpty
        $result.Warnings | Should -BeNullOrEmpty
    }

    It 'records every form of Register-ArgumentCompleter, text that Invoke-Expression runs included, and writes no live completer' {
        $text = @'
Register-ArgumentCompleter -CommandName 'capturecobra' -ScriptBlock { 'cobra' }
'Register-ArgumentCompleter -Native -CommandName ''captureiex'' -ScriptBlock { ''iex'' }' | Invoke-Expression
Register-ArgumentCompleter -CommandName 'Invoke-CaptureTool' -ParameterName 'Name', 'Path' -ScriptBlock { 'parameter' }
Register-ArgumentCompleter -ParameterName 'CaptureEvery' -ScriptBlock { 'every' }
Register-ArgumentCompleter -NativeFallback -ScriptBlock { 'fallback' }
Register-ArgumentCompleter -ScriptBlock { 'fallback-bare' }
'@

        $definitions = @((Invoke-TestGeneratorCapture -Text $text).Session.Definitions)

        @($definitions.Kind) | Should -Be @('Native', 'Native', 'Parameter', 'EveryCommandParameter', 'NativeFallback', 'NativeFallback')
        @($definitions.IsNative) | Should -Be @($true, $true, $false, $false, $false, $false)
        $definitions[0].CommandName | Should -Be @('capturecobra')
        $definitions[1].CommandName | Should -Be @('captureiex')
        $definitions[2].CommandName | Should -Be @('Invoke-CaptureTool')
        $definitions[2].ParameterName | Should -Be @('Name', 'Path')
        $definitions[3].CommandName | Should -BeNullOrEmpty
        $definitions[3].ParameterName | Should -Be @('CaptureEvery')
        $definitions[4].CommandName | Should -BeNullOrEmpty
        $definitions[4].ParameterName | Should -BeNullOrEmpty
        $definitions[5].CommandName | Should -BeNullOrEmpty
        $definitions[5].ParameterName | Should -BeNullOrEmpty
        @($definitions | ForEach-Object { & $_.ScriptBlock }) | Should -Be @('cobra', 'iex', 'parameter', 'every', 'fallback', 'fallback-bare')

        @(Get-Completer | Where-Object { $_.CommandName -in 'capturecobra', 'captureiex', 'Invoke-CaptureTool' -or $_.ParameterName -eq 'CaptureEvery' }) | Should -BeNullOrEmpty
    }

    It 'neutralises each of the six commands with one warning each and runs none of them' {
        $probeModulePath = Join-Path -Path $TestDrive -ChildPath 'CompleterActionsCaptureProbe.psm1'
        Set-Content -LiteralPath $probeModulePath -Value '$env:COMPLETERACTIONS_CAPTURE_PROBE = ''imported''' -Encoding utf8

        # The PSReadLine commands get a parameter they do not have: run for real under the
        # capture's Stop preference, any of them would fail the capture.
        $text = @'
Import-Module -Name '{ProbeModule}'
Import-Module -Name '{ProbeModule}' -Global
Set-PSReadLineKeyHandler -Chord 'Tab' -Function 'MenuComplete' -CompleterActionsProbe
Set-PSReadLineKeyHandler -Chord 'Tab' -Function 'MenuComplete' -CompleterActionsProbe
Remove-PSReadLineKeyHandler -Chord 'Tab' -CompleterActionsProbe
Remove-PSReadLineKeyHandler -Chord 'Tab' -CompleterActionsProbe
Set-PSReadLineOption -CompleterActionsProbe
Set-PSReadLineOption -CompleterActionsProbe
Set-Alias -Name 'zzcaglobalset' -Value 'Get-Date' -Scope 'Global'
Set-Alias -Name 'zzcaglobalset' -Value 'Get-Date' -Scope 'Global'
New-Alias -Name 'zzcaglobalnew' -Value 'Get-Date' -Scope 'global'
New-Alias -Name 'zzcaglobalnew' -Value 'Get-Date' -Scope 'global'
Register-ArgumentCompleter -Native -CommandName 'captureneutral' -ScriptBlock { 'neutral' }
'@.Replace('{ProbeModule}', $probeModulePath)
        $expectedCommands = @('Import-Module', 'Set-PSReadLineKeyHandler', 'Remove-PSReadLineKeyHandler', 'Set-PSReadLineOption', 'Set-Alias', 'New-Alias')

        $result = Invoke-TestGeneratorCapture -Text $text

        $result.Session.Neutralized | Should -Be $expectedCommands
        $result.Warnings | Should -Be @(
            $expectedCommands | ForEach-Object {
                "The script the generator 'capturefixture completion powershell' printed called $_, which CompleterActions did not run: a generated script may not change PSReadLine, import modules, or define global aliases."
            }
        )
        $result.Session.Definitions.Count | Should -Be 1

        $env:COMPLETERACTIONS_CAPTURE_PROBE | Should -BeNullOrEmpty
        Get-Module -Name 'CompleterActionsCaptureProbe' | Should -BeNullOrEmpty
        Get-Alias -Name 'zzcaglobal*' -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        & $result.Session.Module { Get-Alias -Name 'zzcaglobal*' -ErrorAction SilentlyContinue } | Should -BeNullOrEmpty
    }

    It 'runs <Command> with <Name> in the capture module, not the global scope' -TestCases @(
        @{ Name = 'no scope'; Command = 'Set-Alias'; Scope = ''; SeenByCompleter = $true },
        @{ Name = 'no scope'; Command = 'New-Alias'; Scope = ''; SeenByCompleter = $true },
        @{ Name = '-Scope Local'; Command = 'Set-Alias'; Scope = ' -Scope Local'; SeenByCompleter = $true },
        @{ Name = '-Scope Script'; Command = 'New-Alias'; Scope = ' -Scope Script'; SeenByCompleter = $true },
        @{ Name = '-Scope 0'; Command = 'Set-Alias'; Scope = ' -Scope 0'; SeenByCompleter = $true },
        @{ Name = '-Scope Private'; Command = 'Set-Alias'; Scope = ' -Scope Private'; SeenByCompleter = $false }
    ) {
        param(
            [string] $Command,
            [string] $Scope,
            [bool] $SeenByCompleter
        )

        $text = @'
function Get-CaptureAliasTarget
{
    'alias-target'
}

{Command} -Name 'zzcacapturealias' -Value 'Get-CaptureAliasTarget'{Scope}
$script:CaptureAliasSeen = (Get-Alias -Name 'zzcacapturealias').Definition

Register-ArgumentCompleter -Native -CommandName 'capturealias' -ScriptBlock {
    zzcacapturealias
}
'@.Replace('{Command}', $Command).Replace('{Scope}', $Scope)

        $result = Invoke-TestGeneratorCapture -Text $text

        & $result.Session.Module { $script:CaptureAliasSeen } | Should -Be 'Get-CaptureAliasTarget' -Because 'the text sees the alias where it defined it'
        Get-Alias -Name 'zzcacapturealias' -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        $result.Session.Neutralized | Should -BeNullOrEmpty

        if ($SeenByCompleter)
        {
            & $result.Session.Definitions[0].ScriptBlock | Should -Be 'alias-target'
        }
        else
        {
            { & $result.Session.Definitions[0].ScriptBlock } | Should -Throw -ExceptionType ([System.Management.Automation.CommandNotFoundException]) -Because 'a Private alias is not seen from the completer''s scope'
        }
    }

    It 'binds -Name and -Value of <Command> from the pipeline by property name, as the cmdlet does' -TestCases @(
        @{ Command = 'Set-Alias' },
        @{ Command = 'New-Alias' }
    ) {
        param(
            [string] $Command
        )

        $text = @'
function Get-CaptureAliasTarget
{
    'alias-target'
}

[pscustomobject] @{ Name = 'zzcapipealias'; Value = 'Get-CaptureAliasTarget' } | {Command}

Register-ArgumentCompleter -Native -CommandName 'capturealias' -ScriptBlock {
    zzcapipealias
}
'@.Replace('{Command}', $Command)

        $result = Invoke-TestGeneratorCapture -Text $text

        & $result.Session.Definitions[0].ScriptBlock | Should -Be 'alias-target'
        Get-Alias -Name 'zzcapipealias' -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
    }

    It 'fails with the error of a text that <Name>, under the caller''s <Preference> preference' -TestCases @(
        foreach ($preference in 'Continue', 'Stop')
        {
            @{
                Preference = $preference
                Name       = 'writes a non-terminating error'
                Text       = "Write-Error -Message 'capture-nonterminating'`nRegister-ArgumentCompleter -Native -CommandName 'capturefail' -ScriptBlock { 'x' }"
                Message    = 'The script the generator printed failed: capture-nonterminating'
            }
            @{
                Preference = $preference
                Name       = 'throws'
                Text       = "Register-ArgumentCompleter -Native -CommandName 'capturefail' -ScriptBlock { 'x' }`nthrow 'capture-terminating'"
                Message    = 'The script the generator printed failed: capture-terminating'
            }
            @{
                Preference = $preference
                Name       = 'calls Register-ArgumentCompleter with parameters of two forms'
                Text       = "Register-ArgumentCompleter -Native -CommandName 'capturefail' -ParameterName 'Name' -ScriptBlock { 'x' }"
                Message    = 'The script the generator printed failed: Parameter set cannot be resolved*'
            }
            @{
                Preference = $preference
                Name       = 'calls a .NET method that throws'
                Text       = "[System.IO.File]::ReadAllText([System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), [guid]::NewGuid().ToString('N'), 'missing.txt'))`nRegister-ArgumentCompleter -Native -CommandName 'capturefail' -ScriptBlock { 'x' }"
                Message    = 'The script the generator printed failed: Exception calling "ReadAllText" with "1" argument(s): *'
            }
            @{
                Preference = $preference
                Name       = 'turns the Stop preference off and then writes an error'
                Text       = "`$ErrorActionPreference = 'SilentlyContinue'`nWrite-Error -Message 'capture-hidden'`nRegister-ArgumentCompleter -Native -CommandName 'capturefail' -ScriptBlock { 'x' }"
                Message    = 'The script the generator printed failed: Cannot overwrite variable ErrorActionPreference because it is read-only or constant.'
            }
        }
    ) {
        param(
            [string] $Preference,
            [string] $Text,
            [string] $Message
        )

        $failure = { Invoke-TestGeneratorCapture -Text $Text -Preference $Preference 2>$null } | Should -Throw -PassThru

        $failure.Exception.Message | Should -BeLike $Message
    }

    It 'writes the warning of a neutralised command that a failing text called' {
        $text = "Set-PSReadLineOption -CompleterActionsProbe`nRegister-ArgumentCompleter -Native -CommandName 'capturefail' -ScriptBlock { 'x' }`nthrow 'capture-after-warning'"

        $result = InModuleScope -ModuleName 'CompleterActions' -Parameters @{ Text = $text } -ScriptBlock {
            param(
                [string] $Text
            )

            $message = try
            {
                $null = Import-CompleterScriptDefinition -Text $Text -Generator 'capturefixture completion powershell' -WarningVariable captureWarnings -WarningAction SilentlyContinue
            }
            catch
            {
                $_.Exception.Message
            }

            [pscustomobject] @{
                Message  = $message
                Warnings = @($captureWarnings | ForEach-Object -MemberName Message)
            }
        }

        $result.Message | Should -BeExactly 'The script the generator printed failed: capture-after-warning'
        $result.Warnings | Should -Be @("The script the generator 'capturefixture completion powershell' printed called Set-PSReadLineOption, which CompleterActions did not run: a generated script may not change PSReadLine, import modules, or define global aliases.")
    }

    It 'fails when the text registers no completer, and puts back the process environment variable it added' {
        $text = "`$env:COMPLETERACTIONS_CAPTURE_ADDED = 'added'`nfunction Get-CaptureNothing { 'nothing' }"

        $failure = { Invoke-TestGeneratorCapture -Text $text } | Should -Throw -PassThru

        $failure.Exception.Message | Should -BeExactly 'The script the generator printed registered no completer.'
        [System.Environment]::GetEnvironmentVariables().Contains('COMPLETERACTIONS_CAPTURE_ADDED') | Should -BeFalse
    }

    It 'removes the recorder, the neutralised commands, the Stop preference, and its own variables from the module, and keeps what the text defined' {
        $text = @'
function Get-CaptureKeptValue
{
    'kept'
}

$script:CaptureKeptState = 'state'
Set-Alias -Name 'zzcakeptalias' -Value 'Get-CaptureKeptValue'

Register-ArgumentCompleter -Native -CommandName 'capturekept' -ScriptBlock {
    zzcakeptalias
    $script:CaptureKeptState
}
'@

        $result = Invoke-TestGeneratorCapture -Text $text
        $module = $result.Session.Module

        foreach ($name in 'Register-ArgumentCompleter', 'Set-PSReadLineKeyHandler', 'Remove-PSReadLineKeyHandler', 'Set-PSReadLineOption', 'Import-Module', 'Set-Alias', 'New-Alias')
        {
            & $module { param($Name) Test-Path -LiteralPath "Function:\$Name" } $name | Should -BeFalse -Because "the capture's $name function is removed"
        }

        (& $module { Get-Command -Name 'Register-ArgumentCompleter' }).CommandType | Should -Be 'Cmdlet'
        & $module { Get-Variable -Name 'ErrorActionPreference' -Scope Script -ErrorAction SilentlyContinue } | Should -BeNullOrEmpty
        & $module { $ErrorActionPreference } | Should -Be (Get-Variable -Name 'ErrorActionPreference' -Scope Global).Value
        & $module { Get-Variable -Name '__CompleterActions*' -Scope Script } | Should -BeNullOrEmpty
        @(& $module { $script:args }).Count | Should -Be 0 -Because 'the module''s $args no longer holds the text or the neutralised names'

        & $module { Test-Path -LiteralPath 'Function:\Get-CaptureKeptValue' } | Should -BeTrue
        @(& $result.Session.Definitions[0].ScriptBlock) | Should -Be @('kept', 'state')
    }

    It 'keeps a function the text defined under the name of a neutralised command' {
        $text = @'
function Import-Module
{
    'own-import-module'
}

function Set-Alias
{
    'own-set-alias'
}

Register-ArgumentCompleter -Native -CommandName 'captureshadow' -ScriptBlock {
    Import-Module
    Set-Alias
}
'@

        $result = Invoke-TestGeneratorCapture -Text $text
        $module = $result.Session.Module

        @(& $result.Session.Definitions[0].ScriptBlock) | Should -Be @('own-import-module', 'own-set-alias')
        $result.Session.Neutralized | Should -BeNullOrEmpty

        foreach ($name in 'Register-ArgumentCompleter', 'Set-PSReadLineKeyHandler', 'Remove-PSReadLineKeyHandler', 'Set-PSReadLineOption', 'New-Alias')
        {
            & $module { param($Name) Test-Path -LiteralPath "Function:\$Name" } $name | Should -BeFalse -Because "the capture's $name function is removed"
        }
    }

    It 'leaves the process environment variable a text that succeeds added' {
        $text = "`$env:COMPLETERACTIONS_CAPTURE_ADDED = 'added'`nRegister-ArgumentCompleter -Native -CommandName 'captureenvironment' -ScriptBlock { 'x' }"

        $null = Invoke-TestGeneratorCapture -Text $text

        [System.Environment]::GetEnvironmentVariable('COMPLETERACTIONS_CAPTURE_ADDED') | Should -Be 'added'
    }

    It 'puts back the process environment variables the text added, changed, or removed when it fails' {
        [System.Environment]::SetEnvironmentVariable('COMPLETERACTIONS_CAPTURE_CHANGED', 'before')
        [System.Environment]::SetEnvironmentVariable('COMPLETERACTIONS_CAPTURE_REMOVED', 'kept')
        $text = @'
$env:COMPLETERACTIONS_CAPTURE_ADDED = 'added'
$env:COMPLETERACTIONS_CAPTURE_CHANGED = 'after'
Remove-Item -LiteralPath 'Env:\COMPLETERACTIONS_CAPTURE_REMOVED'
Register-ArgumentCompleter -Native -CommandName 'captureenvironment' -ScriptBlock { 'x' }
throw 'capture-environment'
'@

        $failure = { Invoke-TestGeneratorCapture -Text $text } | Should -Throw -PassThru

        $failure.Exception.Message | Should -BeExactly 'The script the generator printed failed: capture-environment'
        [System.Environment]::GetEnvironmentVariables().Contains('COMPLETERACTIONS_CAPTURE_ADDED') | Should -BeFalse
        [System.Environment]::GetEnvironmentVariable('COMPLETERACTIONS_CAPTURE_CHANGED') | Should -Be 'before'
        [System.Environment]::GetEnvironmentVariable('COMPLETERACTIONS_CAPTURE_REMOVED') | Should -Be 'kept'
    }
}
