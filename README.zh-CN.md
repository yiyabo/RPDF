# RPDF

[English](README.md) · [下载 RPDF 2.6.2](https://github.com/yiyabo/RPDF/releases/tag/v2.6.2) · [全文翻译](#全文翻译) · [界面预览](#界面预览) · [接入模型](#接入模型) · [编译与验证](#编译与验证)

一款适用于 macOS、Windows 和 Linux 的 PDF 阅读器。把论文放进分组，划下重点，点批注回到原文。平时可以离线阅读，接上自己的模型后，可以翻译选文，也可以把整篇论文排成中英文对照版。

[![RPDF 阅读界面，左侧浏览页面，中间高亮原文，右侧查看摘录与批注](docs/images/reader.png)](docs/images/reader.png)

## 下载

| 系统 | 安装包 | 压缩包 |
| --- | --- | --- |
| macOS 14 及以上 · Apple Silicon | [DMG](https://github.com/yiyabo/RPDF/releases/download/v2.6.2/RPDF-2.6.2-macOS-arm64.dmg) | [ZIP](https://github.com/yiyabo/RPDF/releases/download/v2.6.2/RPDF-2.6.2-macOS-arm64.zip) |
| Windows · x64 | [EXE 安装版](https://github.com/yiyabo/RPDF/releases/download/v2.6.2/RPDF-2.6.2-Windows-x64-Setup.exe) | [ZIP 免安装版](https://github.com/yiyabo/RPDF/releases/download/v2.6.2/RPDF-2.6.2-Windows-x64-Portable.zip) |
| Ubuntu 24.04 · amd64 | [DEB](https://github.com/yiyabo/RPDF/releases/download/v2.6.2/RPDF-2.6.2-Linux-amd64.deb) | [tar.gz](https://github.com/yiyabo/RPDF/releases/download/v2.6.2/RPDF-2.6.2-Linux-x64.tar.gz) |

[SHA-256 校验值](https://github.com/yiyabo/RPDF/releases/download/v2.6.2/SHA256SUMS.txt) · [Windows 和 Linux 安装、快捷键与备份说明](docs/desktop.md#简体中文)

Windows 版暂未签名，需要较新的 [WebView2 运行时](https://developer.microsoft.com/en-us/microsoft-edge/webview2/)。Ubuntu 用户在下载目录执行 `sudo apt install ./RPDF-2.6.2-Linux-amd64.deb` 即可。压缩包也需要相同的系统库。各平台的文库相互独立。

## 导入文件夹

此功能已在 v2.6.2 之后的主分支加入。把一个文件夹拖入文库，或点「导入 PDF」旁的文件夹按钮。Mac 按 **⇧⌘O**，Windows 和 Linux 按 **Ctrl+Shift+O**。整个过程在本机完成，不用配置 AI。

例如，拖入「论文集」后，`论文集/机器学习/综述` 和 `论文集/统计学/综述` 会分别保留。点「论文集」可以看所有子分组里的文档，同一篇只计一次。点左侧箭头可折叠分组。隐藏项、非 PDF 文件以及不含可读 PDF 的目录会跳过，导入结果中可以展开查看未导入的文件。进入一个有子目录的分组后，中间文库会按文件夹分段显示路径、数量和对应论文。同一篇论文在当前视图只显示一次。

再次导入时，同一路径会沿用已有分组。内容完全相同的 PDF 共用一份文库副本，保留批注和阅读进度。导入只补充新文件和分组归属，原文件夹不会被修改。日后移动或删除原件也不会同步删除文库中的记录。

## 全文翻译

1. 在「AI 模型设置」里接入自己的模型。打开未加密的 PDF，点右侧「翻译 → 全文翻译」。Mac 按 **⇧⌘D**，Windows 和 Linux 按 **Ctrl+Shift+D**。
2. 选择目标语言，按需填写术语表。双栏论文、有插图的文档或扫描件建议选择「视觉排版」，需要模型支持图片输入。「纯文字」只读取文字层，不处理插图。
3. 点击「开始翻译」。RPDF 会优先处理正在读的页面，逐页保存结果。中途可以暂停，保持文档、接口、模型、模式、语言和术语表不变即可续翻。
4. 选择「看译文」或「双语对照」，再点「导出 PDF」。当一页原文译成多页时，左侧会重复显示对应原页。点「LaTeX」可取得可编辑的源码和配图，请将 `figures` 文件夹和 `Translation.tex` 放在一起。

[![RPDF 双语对照窗口，左侧英文原页，右侧中文译本，保留原图与公式](docs/images/translate-pdf.png)](docs/images/translate-pdf.png)

*上图为 Mac 版实际阅读窗口，使用预先整理的双语样文和模拟数据。*

### 安装排版组件

打开「翻译 → 全文翻译」，RPDF 会先用一页中文和公式检查本机的 XeLaTeX。能正常排版就可以直接翻译。缺少组件或试排失败时，点术语表下方的 **「一键安装」**，等到显示「XeLaTeX 已就绪」再点「开始翻译」。

Mac 约下载 **97 MB**，Windows 约 **103 MB**，Linux 约 **84 MB**。RPDF 会下载 [TinyTeX](https://github.com/rstudio/tinytex-releases/releases/tag/v2026.12.04) 和[清单](Resources/Typesetter.json)中的字体、宏包，逐个核对 SHA-256 后解压并试排。组件仅供当前用户的 RPDF 使用，无需管理员权限，不修改系统 PATH。安装时不会发送文档内容或 API 密钥。中途可以取消，下载失败可以重试。

选「稍后」可以先翻译并保存文字。等所有页面翻译完成，装好组件后点「仅重新排版」，就能用本地缓存生成译文和双语 PDF，无需再次调用模型。阅读、标注、问答和划词翻译都不依赖 XeLaTeX。

<details>
<summary>手动安装和补充字体</summary>

- **Mac**　可使用 [MacTeX](https://tug.org/mactex/) 提供的 `/Library/TeX/texbin/xelatex`。
- **Windows**　安装 [TeX Live](https://tug.org/texlive/windows.html)，包含 XeLaTeX 和中文支持。将其 bin 目录加入 PATH 后重启 RPDF。
- **Ubuntu 24.04**　执行 `sudo apt install texlive-xetex texlive-lang-chinese texlive-latex-extra texlive-fonts-recommended tex-gyre fonts-texgyre lmodern`。如需繁体中文、日文或韩文，建议另装 `fonts-noto-cjk fonts-noto-cjk-extra`。

</details>

三端使用同一份[排版模板](Resources/Translation.tex)，依赖 xeCJK、Fandol、Latin Modern、TeX Gyre、fancyhdr 和 needspace。若排版失败，请核对宏包和目标语言的字体，安装后用缓存重排。原图内的标签保留原语言。复杂版面的分栏、裁图和公式可能识别有误，引用数字、公式和原话时请与原文核对。

**隐私和费用**　全文翻译需单独启动。术语表和各页内容会发送至所选接口，视觉模式还包含页面图像。漏译段落可能单独补译，按供应商规则计费。译文和配图缓存在本机，没有额外加密。敏感文档请使用获准的模型服务。

## 在 Mac 上安装

1. 打开 [Releases](https://github.com/yiyabo/RPDF/releases/latest)，下载 DMG 安装包。预编译版本适用于运行 macOS 14 或更高版本的 Apple Silicon Mac。
2. 双击 DMG，将 **RPDF** 拖到右侧的 **Applications** 文件夹，然后弹出磁盘映像。也可使用 ZIP。
3. 打开 RPDF，按 ⌘O 导入 PDF。阅读、分组、搜索和批注都可以离线使用。

发布包使用本地临时签名，未经过 Apple 公证。如果系统阻止打开，可按[编译与验证](#编译与验证)中的步骤自行构建。

**从纸间升级**　退出旧版再打开 RPDF。两者使用同一份文库、模型设置和钥匙串服务，请避免同时运行。确认资料齐全后可移除原来的「纸间.app」，请保留下文列出的文库目录。

## 界面预览

下方截图和使用说明对应原生 Mac 版，点击图片可查看高清原图。翻译和问答截图使用本地模拟回复。

| 文库与分组 | 专注阅读 |
| --- | --- |
| [![文库中的文档封面、星标、分组和继续阅读入口](docs/images/library.png)](docs/images/library.png) | [![收起两侧边栏，专注阅读山野笔记](docs/images/focus.png)](docs/images/focus.png) |
| **选文翻译** | **文档问答** |
| [![在双栏英文论文中选中文字，下方直接显示中文译文](docs/images/translation.png)](docs/images/translation.png) | [![对照潮汐图解阅读带有公式、表格和页码引用的回答](docs/images/equation.png)](docs/images/equation.png) |

## 界面语言

在文库左下角点「语言」，或在阅读界面打开菜单栏的「RPDF → 语言」，可切换「跟随系统」「简体中文」和「English」。跟随系统时，中文系统使用简体中文，其他系统使用英语。切换即时生效，重启后保留选择。

界面语言决定 AI 问答的默认回复语言。翻译目标语言在右侧的「翻译」里单独选择。切换语言不会改写原文、已保存的文档名称、分组或批注。

## 开始阅读

拖动文库栏右侧的分隔线可以调整宽度，RPDF 会记住下次启动时的宽度。

- 打开应用进入文库。顶部可以继续上次阅读，下面可以切换网格与列表。点击封面或文档标题开始阅读，按 ⌘B 在文库和阅读页之间切换。进入时文库轻微放大并淡出，返回时反向过渡。系统开启“减弱动态效果”后只保留短暂的淡入淡出。
- 按 ⌘O 导入一份或多份 PDF，也可以将文件拖入窗口。选中分组再导入，文档会进入该组。重新导入相同内容时沿用已有副本。
- 点分组旁的加号新建分组。将卡片拖入分组，或右键文档，在“添加到分组”中勾选和取消。同一份文档可加入多个组。右键分组可以改名或删除，删除分组会保留文档并将子分组上移一级。
- [拖选文字并点击色点划重点](docs/images/highlight.png)。按 ⇧⌘H 高亮选文，无选区时切换连续高亮。按 Esc 结束该模式。连续高亮优先于自动翻译。
- 右键点击高亮中的任意一行，选择“移除本次高亮”。一次划选的内容会一起移除，包括跨页部分。分两次划的高亮即使颜色相同也互不影响。若附有批注，移除前会先确认。旧版文库里的高亮同样适用。
- 按 ⌘N [给选文写批注](docs/images/note.png)。没有选文时新建当前页批注。用 ⌘Return 保存。点击正文高亮可修改或删除批注。右侧“标注”里点击摘录定位原文。
- 左栏点击页面缩略图跳页，⌘1 切换左栏，⌘2 切换右栏。拖动右栏左边缘可以调整宽度。⇧⌘F 切换专注阅读。
- ⌘F 搜索文档，⌘G 查找下一处，⌘K 搜索文库，⌘L 跳转页码。⌘0 适合宽度，⌘+ 和 ⌘− 缩放。点缩放百分比可选择自动缩放、整页和固定比例。
- ⇧⌘E 导出含标注的 PDF。原文件的既有标注由 PDFKit 显示，RPDF侧栏管理在应用中新增的标注。
- 首次运行附三篇原创示例。文库列表上方的“…”菜单可一次移除，操作会一并移除示例中的个人标注。

## 接入模型

点击文库左下角“AI 模型设置”，或按 ⌘,。选择供应商，核对模型 ID，在应用内填写自己的 API Key。点击“测试连接”会向所选接口发送一句简短测试消息，可能产生少量费用。点击“保存并使用”即可启用。不使用 AI 时无需填密钥。

- [DeepSeek 接口说明](https://api-docs.deepseek.com/)对应 DeepSeek 预设。
- [Kimi 接口说明](https://www.kimi.com/help/kimi-api/api-troubleshooting)列出了国内和国际站点。请按密钥所属平台选择。
- [Gemini 兼容接口](https://ai.google.dev/gemini-api/docs/openai)用于 Gemini 预设。
- [OpenAI 模型说明](https://developers.openai.com/api/docs/models/gpt-5.4-mini)提供预设模型的信息。
- “自定义”接受 OpenAI Chat Completions 兼容的 HTTPS 基础地址或完整的 /chat/completions 地址。本地服务可用 http://127.0.0.1:端口/v1 或 localhost，免密服务可留空密钥。如果所用服务只返回普通 JSON，可关闭流式显示。

不同账号的可用模型可能不同，所有预设的模型 ID 都能直接编辑。密钥按接口保存在 macOS 钥匙串，可在设置里移除。文库中不含密钥。快捷切换供应商时需点击保存生效。更换模型配置后需重新开启自动翻译。

## 问答与翻译

- 按 ⌘J 打开 AI 问答。选择整篇文档、当前页或选中文字，输入问题，点击箭头或按 ⌘Return 发送。选文工具条里的星光按钮可以直接解释选文。生成过程中可停止。点回复中的页码跳到 PDF 对应页。请对照原文核实模型给出的解释与引用。
- 问答发送所选范围的可提取文本、问题以及同一文档在同一接口最近三轮对话的截取片段。长文超过约 65,000 个字符时，按分布、当前页和问题关键词选取片段，回答上方标明页数。聊天按文档区分，仅在本次应用运行中保留。右上角新建对话可清空当前对话。
- 在右栏“翻译”选择目标语言，可打开“选中后自动翻译”。开关默认关闭。手动翻译仍可用选文工具条“译”或 ⇧⌘T。
- 自动模式下，选中文字并稍作停留，译文会浮在选文下方。浮窗可以盖住其他文字，选中段落保持原位。下方空间不足时改放到上方或旁边，长译文可在框内滚动。选文占满阅读区时改用右侧翻译栏。
- 在正文中滚动时，工具条与译框跟随选区。选文滚出阅读区时，浮窗停靠在可见区域的边缘，滚回后重新跟随原文。滚动不会重复请求翻译。点复制可以复制译文，点侧栏图标可在右侧展开同一条结果。按 Esc、点击关闭或取消选区即可收起。连续高亮模式下暂停自动翻译。
- 自动划词翻译会把选文发送给当前供应商。每次划词翻译只包含选中的文字和翻译要求，不附加文档的其他段落或聊天记录。单次选文最多 16,000 个字符。右侧翻译栏可展开原文对照。
- 普通阅读、高亮和批注均不发送文档给模型。在线问答与翻译按供应商规则计费，涉密文档请使用获准的接口或本机服务。
- 文档问答和划词翻译依赖 PDF 文字层。扫描件可以做页面批注，或通过全文翻译的视觉模式交由模型识别。PDF 原文中以图片或特殊字形存储的公式可能无法准确提取。整篇分析需要未加密 PDF，加密文档解锁后可试用当前页或选文范围。
- 模型回复中的 Markdown、表格、代码和 LaTeX 行内及独立公式由本机的 Markdown-it 与 KaTeX 渲染。超宽公式可横向滚动。语法不受支持的公式显示源码。依赖许可在 Resources/Typeset 下。

## 文库与备份

文库在 `~/Library/Application Support/ZhiJianReader/`。Documents 保存导入副本，Library.json 保存分组、阅读位置、摘录和批注。AI.json 仅保存模型设置与翻译偏好。`Translations/` 保存逐页译文、术语表、插图和重排后的译本。应用不会为这些文件额外加密，也不保存 PDF 密码。导入后对原件做的修改不会自动同步。退出应用后备份整个目录即可保留文库。

## 编译与验证

应用使用 Swift、AppKit、SwiftUI 和 PDFKit。构建环境为 macOS 14 或以上、Swift 6 编译器及 macOS 15 SDK。已包含示例 PDF、Markdown-it 15.0.3 和 KaTeX 0.19.1 及字体，构建不需要下载依赖。可在终端中运行以下命令。

```sh
git clone https://github.com/yiyabo/RPDF.git
cd RPDF
./build.sh
open build/RPDF.app
```

脚本会按本机处理器架构编译并做本地签名。可以将独立目标 .app 路径作为 build.sh 的第一个参数。图标由 Tools/Icon.swift 生成。Tools/Samples.py 仅在重新制作示例时使用，需要 ReportLab 及脚本中列出的字体。

安装 Node.js 并联网后，运行 `RPDF_TEST_CLEAN_TEX=1 ./test-translation.sh` 可在隔离目录测试首次安装、取消和损坏文件拦截。已有 XeLaTeX 时，可用 `./test-translation.sh` 测试全文翻译、暂停续翻、缓存读取、排版与双语预览。用 `./test-folders.sh` 检查文件夹导入、重复文件和重启恢复。在图形桌面运行 `./test.sh` 检查文库、选文、标注、导出、双语切换及重启。运行 `./test-ai.sh` 需要 Node.js，会启动仅监听本机回环地址的临时测试服务，校验问答、翻译、公式渲染、钥匙串读写和异常处理。测试使用独立临时文库及随机测试密钥，结束时移除测试密钥。测试消息由 Tools/Mock.mjs 提供，所有线上供应商只做请求构造检查。运行中请保持测试窗口位于前台。日志位于 build 下对应的 QA 或 AI 目录内，正式版不含测试入口。

## 许可证

RPDF 采用 [MIT 许可证](LICENSE)。

## 第三方组件

数学排版使用 [KaTeX](Resources/Typeset/KaTeX-LICENSE.txt)，Markdown 渲染使用 [Markdown-it](Resources/Typeset/MarkdownIt-LICENSE.txt)。依赖的版权声明随仓库一并提供，见 [第三方声明](THIRD_PARTY_NOTICES.txt)。

## 社区友链

[LINUX DO](https://linux.do/)
