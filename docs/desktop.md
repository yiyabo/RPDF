# RPDF for Windows and Linux

[Download RPDF 2.6.2](https://github.com/yiyabo/RPDF/releases/tag/v2.6.2) · [简体中文](#简体中文) · [Build and test](#build-and-test)

| Windows Server 2025 | Ubuntu 24.04 |
| --- | --- |
| [![Windows library](images/desktop-windows.png)](images/desktop-windows.png) | [![Ubuntu library](images/desktop-ubuntu.png)](images/desktop-ubuntu.png) |

*Installed packages on GitHub-hosted runners · 两款安装包在 GitHub 云端系统中的实际截图*

[Reader preview in Chromium · 中文阅读界面预览](images/desktop-reader.png)

## English

- **Windows x64** — Run `Setup.exe` for a per-user installation, or unpack `Portable.zip` and open `RPDF.exe`. Both packages are unsigned and need a current Microsoft Edge WebView2 Runtime. The portable app keeps data in your Windows profile.
- **Ubuntu 24.04 amd64** — From the download directory, run `sudo apt install ./RPDF-2.6.2-Linux-amd64.deb` and open RPDF from the applications menu. Alternatively, unpack the tarball and run `./RPDF/rpdf`. The tarball also requires the [system libraries listed in the package](../desktop/tools/linux.sh), including WebKitGTK 4.1.
- **Other systems** — The desktop packages target x86-64. Testing uses Windows Server 2025 and Ubuntu 24.04 on hosted runners. Other Windows desktops, Linux distributions and display configurations may differ. The [macOS version](../README.md) has its own implementation and library.

On the main branch, drop a folder into the library or press **Ctrl+Shift+O** to [import its PDF subfolders](../README.md#import-a-folder). The report shows new papers, duplicates, new groups and skipped files. A selected parent folder is presented as sections in the main library, so child categories remain visible beside their papers.

Import or drop PDFs, then right-click a book to star it or add it to multiple groups. Drag over text and choose a color. Right-click any line in the highlight to remove the entire selection. Save an annotated copy to share your notes. Choose **Language** in the library to switch between English, Simplified Chinese and your system language.

### Full translation and LaTeX

Open **Translate → Translate PDF** or press **Ctrl+Shift+D**. Choose a target language and a glossary if needed. Vision sends the page image and available text to the selected model. Text only sends the text layer. Your glossary is included. Resume with the same options to reuse saved pages. A different profile, target, mode or glossary can incur new charges.

If RPDF cannot typeset its test page, choose **Install** below the glossary. Allow about 103 MB on Windows or 84 MB on Linux. RPDF checks the files and installs a private copy under `typesetting/` in the app data folder. No administrator privileges are required. Choose **Later** to save text first.

After the translation finishes, choose **Text** to save a plain-text copy or **Rebuild** to typeset from cache. XeLaTeX is required for PDF output. See [installation and font requirements](../README.md#local-typesetting). **Side by side** aligns pages even when a translation runs longer. **LaTeX** exports the source and images into a new `RPDF-LaTeX` subfolder in a directory you choose.

### Local data and AI

RPDF keeps local copies. Identical file contents share one library entry. Back up the entire folder after quitting, including `documents/`, `translations/` and `library.json`. Changes to the original file do not sync. Library metadata, excerpts and notes are stored without extra encryption, even for password-protected files. RPDF does not save PDF passwords.

| Platform | Default library |
| --- | --- |
| Windows | `%LOCALAPPDATA%\studio.zhijian.rpdf.desktop` |
| Linux | `$XDG_DATA_HOME/studio.zhijian.rpdf.desktop`, normally `~/.local/share/studio.zhijian.rpdf.desktop` |

Reading, search and annotations work offline. Optional AI uses DeepSeek, Kimi, Gemini, OpenAI or a custom Chat Completions endpoint. Check the model ID with your provider. Use HTTPS for remote endpoints. HTTP is allowed for loopback models. New API keys are session-only by default. Saving a key requires Windows Credential Manager or the Linux Secret Service.

Chat sends your question, text from the selected scope and up to three recent exchanges for the document and endpoint. Long documents are sampled at roughly 64,000 characters. Selection translation sends the selection with instructions, up to 16,000 characters. **Translate → Auto-translate selections** is off by default. Enabling it sends new selections automatically. A provider may charge for these requests. Chat history is in memory only. Math and Markdown render locally.

For scanned pages, use Vision with an image-capable model. Text-only features need a text layer. Export of encrypted PDFs is unsupported. The notes sidebar manages marks made in this library. Fonts and text order can differ on complex layouts. Keep originals and verify exported copies.

## 简体中文

- **Windows x64**　运行 `Setup.exe` 安装到当前用户，或解压 `Portable.zip` 后打开 `RPDF.exe`。两个包都需要较新的 WebView2 运行时，暂未做代码签名。免安装版的文库也保存在 Windows 用户目录下。
- **Ubuntu 24.04 amd64**　在下载目录执行 `sudo apt install ./RPDF-2.6.2-Linux-amd64.deb`，然后在应用菜单打开 RPDF。也可以解压压缩包运行 `./RPDF/rpdf`。压缩包同样依赖 WebKitGTK 4.1 等[系统库](../desktop/tools/linux.sh)。
- **测试范围**　云端测试环境为 Windows Server 2025 和 Ubuntu 24.04，架构均为 x86-64。其他 Windows 桌面版本、Linux 发行版和显示环境可能有差异。[Mac 版](../README.zh-CN.md)继续使用原生实现，各平台文库互不同步。

使用主分支构建时，可把文件夹拖进文库或按 **Ctrl+Shift+O** [保留目录分组](../README.zh-CN.md#导入文件夹)。导入后会显示新增文档、重复文件、新分组和未导入的条目。选中有子目录的父分组后，中间文库会按子分类分段展示论文。

导入 PDF 后，右键文档即可加星或放进多个分组。拖选文字后点色块高亮，右键任意一行可移除本次高亮。文库左下角的「语言」可切换中文、英文或跟随系统。

### 全文翻译与排版

打开右侧「翻译 → 全文翻译」，或按 **Ctrl+Shift+D**。选择语言，可选填术语表。「视觉排版」发送原页图像和可提取的文字，「纯文字」仅发送文字层，两种模式都会发送术语表。保持原来的设置即可续翻。更改模型、接口、目标语言、模式或术语表可能产生新的 API 费用。

若 XeLaTeX 不可用，点术语表下的「一键安装」。Windows 约下载 103 MB，Linux 约 84 MB。文件校验通过后，组件会装在应用数据目录的 `typesetting/` 中，无需管理员权限。也可以点「稍后」先翻译文字。

译完可用「导出文字」保存文本。安装 [XeLaTeX 和字体](../README.zh-CN.md#安装排版组件)后，可用「仅重新排版」生成 PDF。「双语对照」按原页对齐，译文超过一页也能回看同一原页。「LaTeX」在所选目录创建 `RPDF-LaTeX` 文件夹，内含源码与配图。

### 备份与隐私

退出 RPDF 后，备份上表中的整个目录。`documents/` 保存 PDF 副本，`translations/` 保存译文和排版文件，`library.json` 保存分组、阅读位置、摘录、批注和偏好。相同文件内容共用一份副本，原件的后续修改不会同步。文库没有额外加密，受密码保护的 PDF 也会在本地留下你主动标注的摘录和笔记。应用不会保存 PDF 密码。

阅读、搜索和标注可以离线使用。需要 AI 时，在「AI 模型设置」中选择 DeepSeek、Kimi、Gemini、OpenAI 或自定义兼容接口，核对模型 ID。远程接口需要 HTTPS，本机回环地址可用 HTTP。密钥默认仅本次会话有效，勾选保存后使用 Windows 凭据管理器或 Linux Secret Service。

问答会发送问题、所选范围的正文及该文档在同一接口下最近最多三轮对话。超过约 64,000 字符的长文会节选。聊天记录仅保留在内存中。划词翻译发送翻译指令和选文，每次最多 16,000 字符。右侧「翻译 → 选中后自动翻译」默认关闭，开启后会自动将新选文发送给模型，可能产生费用。公式和 Markdown 在本地渲染。

纯图片扫描件可尝试视觉排版；文字层相关功能需先做 OCR。暂不支持导出加密 PDF。标注侧栏只管理在这个文库中新建的标注。复杂排版的文字顺序和字体可能有差异，请保留原件并检查导出的副本。

## Shortcuts · 快捷键

| Action | Windows / Linux |
| --- | --- |
| Import · 导入 | Ctrl+O |
| Import folder · 导入文件夹 | Ctrl+Shift+O |
| Library / reader · 文库与阅读页切换 | Ctrl+B |
| Search library / document · 搜文库或当前文档 | Ctrl+K / Ctrl+F |
| Pages / inspector · 左右侧栏 | Ctrl+1 / Ctrl+2 |
| Focus / fit width · 专注模式或适合宽度 | Ctrl+Shift+F / Ctrl+0 |
| Highlight · 高亮 | Ctrl+Shift+H |
| New note / save · 新建或保存批注 | Ctrl+N / Ctrl+Enter |
| Translate PDF · 全文翻译 | Ctrl+Shift+D |
| Translate / chat · 翻译或问答 | Ctrl+Shift+T / Ctrl+J |
| Model settings · 模型设置 | Ctrl+, |
| Export annotated PDF · 导出含标注的副本 | Ctrl+Shift+E |

## Build and test

The [desktop source](../desktop) uses Tauri, Rust, PDF.js and pdf-lib. The example PDFs, Markdown renderer and KaTeX assets come from [Resources](../Resources). The Swift macOS application builds separately.

Install stable Rust and Node.js 22. On Windows use the MSVC toolchain with the Visual Studio C++ build tools, Windows SDK and WebView2. On Ubuntu 24.04 follow the package list in [the workflow](../.github/workflows/desktop.yml).

在仓库根目录运行以下命令。Windows 需要 MSVC 工具链、Windows SDK 和 WebView2，Ubuntu 的依赖列表见上方工作流。两个平台都需要 Rust stable 和 Node.js 22。

```sh
cd desktop
npm ci --ignore-scripts
npm test
npm run build
cargo test --manifest-path native/Cargo.toml --locked
cargo build --manifest-path native/Cargo.toml --release --locked
```

Run `native/target/release/rpdf` (Windows uses `rpdf.exe`). For packages, use `./tools/windows.ps1` with NSIS or `bash tools/linux.sh` on Ubuntu. Packages are written to `desktop/out/`.

The smoke tests use system XeLaTeX if available. Set `RPDF_TEST_CLEAN_TEX=1` to require a fresh download and installation as in CI. The [desktop workflow](https://github.com/yiyabo/RPDF/actions/workflows/desktop.yml) builds a separate smoke-test app, runs it twice with a temporary library and a loopback mock server, then rebuilds production assets and installs the package. To repeat the interactive tests from `desktop/` in a graphical session, run the following. Rebuild the production bundle before packaging.

集成测试会使用本机 XeLaTeX，缺少时会联网下载安装。设置 `RPDF_TEST_CLEAN_TEX=1` 可强制验证首次安装。测试使用临时文库、自带示例和本机模拟接口，无需密钥。以下命令需要图形会话。打包前请重新执行上面的正式构建命令。

```sh
npm run build:test
cargo build --manifest-path native/Cargo.toml --release --locked --features smoke
node tools/smoke.mjs
```
