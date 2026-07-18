using System.Diagnostics;
using System.Text.Json;

namespace ReadingGlow.Windows.Services;

public enum TranslationAvailability
{
    Ready,
    NeedsInstallation,
    Unavailable,
}

public sealed class OfflineTranslationService : IDisposable
{
    private readonly string _engineRoot;
    private readonly string _scriptPath;
    private readonly PythonCommand? _python;
    private bool _disposed;

    public OfflineTranslationService()
    {
        var localData = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        _engineRoot = Path.Combine(localData, "Reading Glow", "OfflineEngine");
        _scriptPath = Path.Combine(AppContext.BaseDirectory, "Resources", "offline_translate.py");
        _python = FindPython();
    }

    public async Task<TranslationAvailability> GetAvailabilityAsync()
    {
        if (_python is null || !File.Exists(_scriptPath))
        {
            return TranslationAvailability.Unavailable;
        }

        try
        {
            var result = await RunAsync("status").ConfigureAwait(false);
            return result.Status == "ready"
                ? TranslationAvailability.Ready
                : TranslationAvailability.NeedsInstallation;
        }
        catch
        {
            return TranslationAvailability.Unavailable;
        }
    }

    public async Task InstallAsync()
    {
        var result = await RunAsync("install").ConfigureAwait(false);
        EnsureSuccess(result);
    }

    public async Task<string> TranslateAsync(string text)
    {
        var result = await RunAsync("translate", text).ConfigureAwait(false);
        EnsureSuccess(result);
        return result.Translation ?? throw new InvalidOperationException("离线翻译没有返回结果");
    }

    private async Task<TranslationResponse> RunAsync(string command, string? text = null)
    {
        if (_python is null)
        {
            throw new InvalidOperationException("没有找到 Python 3。请先安装 Python 3。");
        }

        Directory.CreateDirectory(_engineRoot);
        var info = new ProcessStartInfo
        {
            FileName = _python.FileName,
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
        };

        foreach (var argument in _python.PrefixArguments)
        {
            info.ArgumentList.Add(argument);
        }

        info.ArgumentList.Add(_scriptPath);
        info.ArgumentList.Add("--root");
        info.ArgumentList.Add(_engineRoot);
        info.ArgumentList.Add(command);
        if (text is not null)
        {
            info.ArgumentList.Add(text);
        }

        using var process = Process.Start(info) ?? throw new InvalidOperationException("无法启动 Python 3");
        var output = await process.StandardOutput.ReadToEndAsync().ConfigureAwait(false);
        var error = await process.StandardError.ReadToEndAsync().ConfigureAwait(false);
        await process.WaitForExitAsync().ConfigureAwait(false);

        var jsonLine = output.Split('\n', StringSplitOptions.RemoveEmptyEntries).LastOrDefault();
        if (string.IsNullOrWhiteSpace(jsonLine))
        {
            throw new InvalidOperationException(string.IsNullOrWhiteSpace(error) ? "离线引擎没有返回状态" : error.Trim());
        }

        return JsonSerializer.Deserialize<TranslationResponse>(jsonLine)
            ?? throw new InvalidOperationException("无法读取离线引擎状态");
    }

    private static void EnsureSuccess(TranslationResponse result)
    {
        if (!result.Ok)
        {
            throw new InvalidOperationException(result.Error ?? "离线翻译失败");
        }
    }

    private static PythonCommand? FindPython()
    {
        foreach (var candidate in new[]
        {
            new PythonCommand("python", Array.Empty<string>()),
            new PythonCommand("python.exe", Array.Empty<string>()),
            new PythonCommand("py.exe", new[] { "-3" }),
        })
        {
            try
            {
                using var process = Process.Start(new ProcessStartInfo
                {
                    FileName = candidate.FileName,
                    UseShellExecute = false,
                    CreateNoWindow = true,
                    RedirectStandardOutput = true,
                    RedirectStandardError = true,
                    ArgumentList = { "--version" },
                });
                process?.WaitForExit(1500);
                if (process?.ExitCode == 0)
                {
                    return candidate;
                }
            }
            catch
            {
                // Try the next Python launcher name.
            }
        }

        return null;
    }

    public void Dispose()
    {
        _disposed = true;
    }

    private sealed record PythonCommand(string FileName, IReadOnlyList<string> PrefixArguments);

    private sealed class TranslationResponse
    {
        public bool Ok { get; set; }
        public string? Status { get; set; }
        public string? Translation { get; set; }
        public string? Error { get; set; }
    }
}
