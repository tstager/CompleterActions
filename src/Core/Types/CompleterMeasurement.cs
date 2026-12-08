using AllowNullAttribute = System.Diagnostics.CodeAnalysis.AllowNullAttribute;

namespace CompleterActions;

/// <summary>
/// One call of a registered completer, timed, as <c>Measure-Completer</c> emits it. Every string
/// property defaults to an empty string and stores an empty string when it is assigned
/// <see langword="null"/>.
/// </summary>
public sealed class CompleterMeasurement
{
    private string key = string.Empty;
    private string runtimeKey = string.Empty;
    private string commandName = string.Empty;
    private string parameterName = string.Empty;
    private string inputText = string.Empty;
    private string wordToComplete = string.Empty;
    private string error = string.Empty;

    /// <summary>The module's key for the measured target.</summary>
    [AllowNull]
    public string Key { get => key; set => key = value ?? string.Empty; }

    /// <summary>The key of the entry in the runtime's completer dictionary.</summary>
    [AllowNull]
    public string RuntimeKey { get => runtimeKey; set => runtimeKey = value ?? string.Empty; }

    /// <summary>The command the completer targets.</summary>
    [AllowNull]
    public string CommandName { get => commandName; set => commandName = value ?? string.Empty; }

    /// <summary>The parameter the completer targets; empty for a native completer.</summary>
    [AllowNull]
    public string ParameterName { get => parameterName; set => parameterName = value ?? string.Empty; }

    /// <summary>Whether the completer is a native command completer.</summary>
    public bool IsNative { get; set; }

    /// <summary>The kind of completer.</summary>
    public CompleterType CompleterType { get; set; }

    /// <summary>The state of the target just before it was measured.</summary>
    public CompleterState State { get; set; }

    /// <summary>The input line the completer was called for: the one given, or the default line.</summary>
    [AllowNull]
    public string InputText { get => inputText; set => inputText = value ?? string.Empty; }

    /// <summary>The cursor position in <see cref="InputText"/>.</summary>
    public int CursorPosition { get; set; }

    /// <summary>The word passed to the completer.</summary>
    [AllowNull]
    public string WordToComplete { get => wordToComplete; set => wordToComplete = value ?? string.Empty; }

    /// <summary>
    /// How long loading a <c>Pending</c> target took, in milliseconds, excluding the call;
    /// <see langword="null"/> for a target in any other state.
    /// </summary>
    public double? LoadMilliseconds { get; set; }

    /// <summary>
    /// How long the call took, in milliseconds, from its start to the end of its output;
    /// <see langword="null"/> when the completer was not called.
    /// </summary>
    public double? ElapsedMilliseconds { get; set; }

    /// <summary>
    /// The number of items the completer returned that PowerShell 7.7 turns into matches: every item
    /// that <see cref="DiscardedCount"/> does not count, an item that is itself a collection counting
    /// once; <see langword="null"/> when the completer was not called.
    /// </summary>
    public int? ResultCount { get; set; }

    /// <summary>
    /// The number of items the completer returned that PowerShell 7.7 discards: <see langword="null"/>;
    /// when the completer returned a single item, an item whose base object is the empty string, whatever
    /// its text; an item that is not a <see cref="System.Management.Automation.CompletionResult"/> and whose
    /// text is empty, which PowerShell 7.4 to 7.6 fail the whole completion on; and an item whose
    /// <see cref="object.ToString"/> throws, which every engine fails the completion on.
    /// <see langword="null"/> when the completer was not called, exactly when <see cref="ResultCount"/> is.
    /// </summary>
    public int? DiscardedCount { get; set; }

    /// <summary>The number of non-terminating errors the completer wrote.</summary>
    public int ErrorCount { get; set; }

    /// <summary>
    /// The terminating error the call raised, the error the load failed with, or why the completer was
    /// not called; empty otherwise.
    /// </summary>
    [AllowNull]
    public string Error { get => error; set => error = value ?? string.Empty; }
}
