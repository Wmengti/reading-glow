# Reading Glow for Windows

Reading Glow 的 Windows 版本：在网页或其他支持 Windows UI Automation 的应用中划选英文，松开鼠标后自动显示简体中文翻译。

这个项目和 macOS 版本一样，按“源码开源、每个人本地构建”设计。它不提供预编译安装包，也不需要用户把文本复制到剪贴板。

## 当前实现

- C# + WinUI 3 + Windows App SDK。
- 免安装、unpackaged 本地构建，适合从 GitHub 下载后自己编译。
- 全局监听鼠标拖选结束，然后使用 Windows UI Automation 的 TextPattern 读取当前选区。
- 不模拟 `Ctrl+C`，不读取或修改剪贴板。
- 复用仓库里的 `Resources/offline_translate.py`，使用 Argos Translate 英语 → 简体中文离线引擎。
- 首次使用时显示“下载离线包”，之后翻译只在本机运行。

## 构建环境

需要在 Windows 10 1809 或更高版本（推荐 Windows 11）上构建：

- Visual Studio 的 WinUI 应用开发工作负载，或支持 Windows App SDK 的 .NET SDK。
- .NET 8 SDK。
- Python 3。首次下载离线引擎时需要网络访问 PyPI 与 Argos 上游模型源。

当前开发机是 macOS，无法在本机完成真实的窗口、鼠标划选与浏览器兼容性验证；请在 Windows 上运行下面的命令完成最终体验测试。

仓库还包含 `.github/workflows/windows-build.yml`：推送 Windows 代码后，GitHub Actions 会使用 Windows 云端运行器检查离线脚本、编译发布应用，并核对 `.exe` 与离线引擎是否完整。工作流成功后可在该次运行的 Artifacts 中下载 `reading-glow-windows-x64`。GitHub 托管运行器没有可靠的交互式桌面，因此自动构建不能代替一台真实 Windows 电脑上的窗口和划选测试。

## 本地构建

在 `tools/ReadingGlow/Windows` 目录打开 PowerShell：

```powershell
.\scripts\build-windows.ps1
Start-Process .\publish\ReadingGlow.Windows.exe
```

第一次划选英文时，结果卡片会提示下载约 67 MB 的本地运行组件和语言包。下载完成后，后续翻译不需要网络。

## 选区兼容性

Windows UI Automation 只有在目标应用公开 TextPattern 选区时才能直接读取文字。Chrome、Edge、常见编辑器和 Office 应用应优先测试；管理员权限窗口、安全桌面或不公开 UI Automation 选区的页面可能无法读取，应用会提示“没有读到选中的文字”，不会偷偷执行复制。
