# Reading Glow

一个为英文阅读做的小型 macOS 菜单栏工具。它并不修改 Codex 的内置浏览器：在任何 App 中用鼠标划选英文，松开后就会自动在光标旁显示简体中文翻译。

Windows 版本位于 [`Windows/`](Windows/)，使用 C# + WinUI 3，划选读取方式改用 Windows UI Automation。

这个项目按“开源、本地构建”设计：每个人从 GitHub 获取源码后，都在**自己的 Mac**上编译自己的 App；本项目不提供预编译安装包，也不需要 Apple 开发者账号或钥匙串密码。

## 先看这里：谁可以顺利使用

Reading Glow 目前适合愿意在自己 Mac 上从源码构建的人。它不是一个“下载 `.app` 后双击安装”的发行版。

满足下面条件时，安装流程应当是顺利的：

- macOS 15 或更高版本，Apple Silicon 与 Intel Mac 都可以。
- 已安装 Xcode Command Line Tools，并且系统能运行 `python3`。
- 第一次下载离线翻译包时可以访问 PyPI 与 Argos Translate 的上游模型源。
- 愿意亲自在系统设置中为本机生成的 Reading Glow 打开一次「辅助功能」。这是 macOS 的安全要求，应用不能替你打开。

你从 GitHub 下载到的是**源码**，不会包含作者的 App、辅助功能授权、离线模型、剪贴板内容或任何个人密钥。运行构建脚本后，会在你的电脑本地生成一份 Reading Glow，并为这份本地构建生成独有的 App 身份；其他人的权限和构建不会影响你。

## 翻译方式与隐私

Reading Glow 不再依赖 macOS 的系统翻译服务。首次翻译时，它会自动识别本机尚未有离线包，并显示「下载离线包」按钮；**只有用户点击后**才会进行首次下载。

- 使用 [Argos Translate](https://github.com/argosopentech/argos-translate) 作为本地翻译引擎，Python 包固定为 `argostranslate==1.11.0`。
- 会从 Argos 的上游包索引下载英语 → 中文模型，当前约 67 MB；运行组件和模型只写入 `~/Library/Application Support/Reading Glow/OfflineEngine/`，不会写入这个 Git 仓库或 App 包。
- 下载成功后，划选文本只在本机处理，不会发送给 Apple 或在线翻译 API。首次下载需要网络，之后翻译不需要网络。
- 第一次翻译会载入本地模型，通常需要几秒；Reading Glow 会把引擎保留在后台，后续翻译不再重复载入模型。
- 首次下载会从 PyPI 获取运行组件、从 Argos 上游获取模型；这是第三方依赖下载，不会被 App 静默执行。
- Argos 上游当前没有为所有模型提供足够清晰的单独授权说明。因此项目不随源码或 App 重新分发模型；每位使用者在自己的电脑上直接下载，并应自行确认上游的许可证与适用性。

## 设计边界

- 主流程不需要用户复制、按快捷键或再点一次图标：有辅助功能权限时，鼠标划选英文并松开后会直接开始翻译。
- 主流程优先通过辅助功能读取鼠标刚刚划选的文字；若 Codex 内置浏览器等页面不公开辅助功能选区，才会在后台临时读取一次并立即恢复原剪贴板。用户不需要按 `⌘C`，应用也不会保存剪贴板内容或划选历史。
- 第一次启动会请求一次「辅助功能」权限；这是跨 App 读取选区所必需的权限。若暂时不开启，它不会在之后每次启动时重复弹窗。
- `⌥⌘T` 保留为备用方式：它会读取当前选区；只有辅助功能读不到时，才使用同样的临时兼容读取。
- 首次构建会在 `build/`（已被 Git 忽略）生成一条随机的本地 App 身份。后续重新构建会持续使用它，让 macOS 将更新后的 Reading Glow 认作同一个本地 App；不创建证书、不访问钥匙串、也不会要求输入密码。

## 安装：从 GitHub 源码构建

### 1. 准备系统工具

先确认终端能运行下面两条命令：

```zsh
xcode-select -p
python3 --version
```

如果第一条失败，请执行：

```zsh
xcode-select --install
```

完成安装后重新打开终端。若第二条失败，请安装 Python 3；Reading Glow 会依次查找系统、Homebrew 与常见本地路径中的 `python3`。

### 2. 构建并打开 App

克隆项目后，进入项目目录并运行：

```zsh
cd "ReadingGlow"
zsh ./scripts/build-app.sh
open "dist/Reading Glow.app"
```

这一步只会在本机生成 `dist/Reading Glow.app`。它不会访问钥匙串，也不会要求输入电脑密码。

### 3. 第一次打开：允许辅助功能

第一次打开时，macOS 会显示「Reading Glow 想使用辅助功能来控制这台电脑」的系统提示。点击「打开系统设置」，然后在「隐私与安全性 → 辅助功能」中打开 Reading Glow。

这是一次性的人工授权，应用无法自动替你打开；授权后回到文章页面即可。若错过或拒绝了提示，可从菜单栏的 Reading Glow 图标选择「打开辅助功能授权」。

### 4. 第一次翻译：下载离线包

在网页中用鼠标划选英文并松开。Reading Glow 会显示结果卡片；第一次会出现「下载离线包」按钮。点击后会下载：

- 离线运行组件与英语 → 简体中文模型，当前约 67 MB。
- 保存位置为 `~/Library/Application Support/Reading Glow/OfflineEngine/`，不会写入 Git 仓库或 App 包。
- 下载期间需要网络；成功后翻译只在本机进行，不再访问在线翻译服务。

首次翻译需要加载模型，可能需要几秒。只要不退出 Reading Glow，模型会留在后台，之后的划词会更快。

### 5. 后续更新

这条本地 App 身份只在这份克隆目录中有效。以后从 GitHub 更新源码后，只需再次运行：

```zsh
zsh ./scripts/build-app.sh
open "dist/Reading Glow.app"
```

不要把 `build/` 或 `dist/` 提交到 GitHub；项目的 `.gitignore` 已排除它们。

## 常见情况

### 没有弹出辅助功能提示，或无法自动翻译

从菜单栏的 Reading Glow 图标选择「打开辅助功能授权」，在系统设置中确认 Reading Glow 已打开。然后回到网页，重新划选英文。

### 提示没有 Python 3

先安装 Xcode Command Line Tools；若仍没有 `python3`，可安装 Homebrew Python 或其他官方 Python 3 发行版，再重启 Reading Glow。

### 第一次离线包下载失败

确认网络可以访问 PyPI 与 Argos Translate 上游服务，然后重新划选英文并点击下载。公司网络、防火墙或代理可能阻止首次下载；模型已经安装成功后，后续翻译无需联网。

### 为什么每个人都要重新打开一次辅助功能

macOS 按“这台 Mac、这个用户、这份本地 App 身份”保存辅助功能权限。GitHub 源码不能替其他电脑预先授权。

### “只授权一次”具体指什么

- 是同一台 Mac、同一个 macOS 用户、同一份本地克隆目录的一次授权；不是 GitHub 项目替所有人的电脑统一授权。
- 每个人都必须亲自在系统设置中打开一次「辅助功能」。macOS 不允许 App 自动替人打开该开关。
- 正常 `git pull` 后重新运行 `build-app.sh`，本地 App 身份不变，所以不应再次请求授权。
- 如果删除了 `build/local-bundle-identifier`（包括主动清空 `build/` 或执行 `git clean -xfd`）、换了 macOS 用户，或重新克隆到新目录，系统会把它视为新 App，需要再次授权。

### 安全说明

这个模式适用于“我看过/信任这份开源源码，并在自己的 Mac 上构建给自己用”。它使用稳定的本地 designated requirement 来维持 macOS 授权，但不像 Developer ID 证书那样提供第三方发布者验证；若未来改为提供预编译 App，应改用 Developer ID 签名与公证。

## 当前版本

- 鼠标划选英文并松开后自动翻译；`⌥⌘T` 仅作备用
- 英语 → 简体中文的本机离线翻译
- 首次自动发现离线包缺失，并明确显示下载按钮与大小
- 鼠标旁半透明结果卡片，原文与译文均可直接阅读
- 点击结果卡片外任意位置即可收起；下一次划选会重新出现
- 菜单栏入口可重新打开上一次结果

后续适合加入：词典式释义、发音、收藏生词到 Obsidian，以及可选的 DeepL / OpenAI 翻译引擎。

## 公开仓库前

发布前请确认以下两件事：

1. 选择并加入开源许可证。许可证会决定他人能否、以及以什么条件使用或再发布你的代码；本仓库目前不默认替作者作出这一法律授权选择。
2. 只提交源码、README、`Resources/`、`Sources/`、`scripts/` 与 `.gitignore`。不要提交 `build/`、`dist/`、离线模型或任何个人配置；它们已经被 `.gitignore` 排除。
