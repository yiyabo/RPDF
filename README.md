# RPDF

[简体中文](README.zh-CN.md) · [Download RPDF 2.6.2](https://github.com/yiyabo/RPDF/releases/tag/v2.6.2) · [Translate a PDF](#translate-a-pdf) · [Screenshots](#screenshots) · [Build from source](#build-from-source)

RPDF is a PDF reader for macOS, Windows and Linux. Group papers by project, highlight a passage across pages and jump from a note back to the text. Read offline or connect your own model to translate a selection or a whole paper.

[![Read, highlight and review notes in RPDF](docs/images/reader-en.png)](docs/images/reader-en.png)

## Download

| System | Installer | Archive |
| --- | --- | --- |
| macOS 14+ · Apple Silicon | [DMG](https://github.com/yiyabo/RPDF/releases/download/v2.6.2/RPDF-2.6.2-macOS-arm64.dmg) | [ZIP](https://github.com/yiyabo/RPDF/releases/download/v2.6.2/RPDF-2.6.2-macOS-arm64.zip) |
| Windows · x64 | [Setup EXE](https://github.com/yiyabo/RPDF/releases/download/v2.6.2/RPDF-2.6.2-Windows-x64-Setup.exe) | [Portable ZIP](https://github.com/yiyabo/RPDF/releases/download/v2.6.2/RPDF-2.6.2-Windows-x64-Portable.zip) |
| Ubuntu 24.04 · amd64 | [DEB](https://github.com/yiyabo/RPDF/releases/download/v2.6.2/RPDF-2.6.2-Linux-amd64.deb) | [Tarball](https://github.com/yiyabo/RPDF/releases/download/v2.6.2/RPDF-2.6.2-Linux-x64.tar.gz) |

[SHA-256 checksums](https://github.com/yiyabo/RPDF/releases/download/v2.6.2/SHA256SUMS.txt) · [Windows and Linux installation, shortcuts and data locations](docs/desktop.md)

Windows builds are unsigned and require a current [WebView2 Runtime](https://developer.microsoft.com/en-us/microsoft-edge/webview2/). On Ubuntu, run `sudo apt install ./RPDF-2.6.2-Linux-amd64.deb`. The tarball requires the same shared libraries. Each platform keeps its own local library.

## Import a folder

Available on the main branch after v2.6.2. Drop a folder onto the library or use **⇧⌘O** on Mac and **Ctrl+Shift+O** on Windows or Linux. RPDF mirrors the folder names and nesting locally. This works offline without an AI provider.

For example, dropping `Papers` with `Papers/Methods/Review` and `Papers/Statistics/Review` creates two separate Review groups. Click Papers to see every paper in the tree once, or use the arrows to collapse branches. RPDF skips hidden entries, non-PDF files and folders without readable PDFs. The import report lists any unreadable PDFs. When a group has subfolders, the main library shows the papers in folder sections with their path and count. Each paper appears once in the visible section list.

Matching folder paths reuse the same groups. Identical imported PDFs share a library copy, including its annotations and reading position. Reimporting adds new files and memberships. It leaves old entries in place and does not watch or modify the source folder.

## Translate a PDF

1. Connect a provider in **AI Settings**. Open an unencrypted PDF and select **Translate → Translate PDF**. The shortcut is **⇧⌘D** on Mac and **Ctrl+Shift+D** on Windows and Linux.
2. Choose a language and optionally add a glossary. **Vision** sends a page image and the available text to a model that accepts images. Choose it for columns, figures or scans. **Text only** sends the text layer and skips illustrations.
3. Start the translation. RPDF prioritizes the current page and caches completed pages. You can pause and resume with the same file, endpoint, model, mode, language and glossary.
4. Choose **Translation** or **Side by side**, then **Export PDF**. When a translation spans several pages, the original page stays on the left. The **LaTeX** button gives you the editable source and figures. Keep the `figures` folder next to `Translation.tex`.

[![RPDF showing an English shoreline example and its Chinese translation, including the figure and equation](docs/images/translate-pdf-en.png)](docs/images/translate-pdf-en.png)

*The screenshot shows the Mac viewer with a prepared bilingual example and illustrative data.*

### Local typesetting

Open **Translate → Translate PDF**. RPDF tests the local XeLaTeX installation with a sample page of Chinese text and math. If it works, you can start right away. Otherwise, choose **Install** next to the download size. Once you see **XeLaTeX is ready**, choose **Translate**.

The download is about **97 MB on Mac, 103 MB on Windows and 84 MB on Linux**. RPDF fetches [TinyTeX](https://github.com/rstudio/tinytex-releases/releases/tag/v2026.12.04) and the fonts and packages in its [download manifest](Resources/Typesetter.json). It verifies each SHA-256 before extraction and tests the result. Setup is private to RPDF, needs no administrator privileges and leaves your system PATH alone. It sends no document content or API key. You can cancel and retry.

Choose **Later** to translate and save text first. After all pages are cached, install the component and choose **Rebuild locally** on Mac or **Rebuild** on Windows and Linux. This uses the saved pages without any further model requests. Reading, annotations, chat and selection translation work without XeLaTeX.

<details>
<summary>Manual installation and additional fonts</summary>

- **Mac** — [MacTeX](https://tug.org/mactex/) provides XeLaTeX in `/Library/TeX/texbin`.
- **Windows** — Install [TeX Live](https://tug.org/texlive/windows.html) with XeLaTeX and Chinese language support. Restart RPDF after adding its bin directory to PATH.
- **Ubuntu 24.04** — Run `sudo apt install texlive-xetex texlive-lang-chinese texlive-latex-extra texlive-fonts-recommended tex-gyre fonts-texgyre lmodern`. For additional CJK languages, install `fonts-noto-cjk fonts-noto-cjk-extra`.

</details>

The shared [template](Resources/Translation.tex) uses xeCJK, Fandol, Latin Modern, TeX Gyre, fancyhdr and needspace. Check the fonts for your target language. If compilation fails, check the TeX installation and use the saved text to rebuild. Equations, captions, figure crops and reading order can be wrong. Labels inside a copied figure retain the source language. Verify numbers, formulas and quotations against the original.

**Privacy and cost.** Full translation starts only when requested. It sends the glossary and the selected page content to your configured provider, potentially for every page, including additional requests for untranslated passages. API charges may apply. Translations and source images are cached on this computer without extra encryption. Keep sensitive documents on an approved endpoint.

## Install on macOS

1. Download the **DMG** from [Releases](https://github.com/yiyabo/RPDF/releases/latest). The prebuilt app requires an Apple Silicon Mac running macOS 14 or later.
2. Open the disk image, drag **RPDF** into **Applications**, then eject the image. A ZIP is also available.
3. Open RPDF and press **⌘O** to import PDFs. Reading, search, highlights and notes work offline.

The downloadable app is ad hoc signed and has not been notarized by Apple. If macOS blocks opening it, you can [build it locally](#build-from-source).

**Upgrading from 纸间 (ZhiJian)** — Quit the old app before installing RPDF. Both versions use the same library, settings and Keychain service. Run only one copy at a time. You can remove the old app bundle after verifying your library. Keep the data folder described below.

## Screenshots

The screenshots and instructions below cover the native macOS app. Click an image for the full-size view. The translation and chat examples use a local demo service.

| Library | Focus mode |
| --- | --- |
| [![RPDF library with starred documents, groups and a shortcut to resume reading](docs/images/library-en.png)](docs/images/library-en.png) | [![A page of field notes with both sidebars hidden](docs/images/focus-en.png)](docs/images/focus-en.png) |
| **Translate a selection** | **Ask about the document** |
| [![An English translation floating beside a selected Chinese passage](docs/images/translation-en.png)](docs/images/translation-en.png) | [![A diagram of the shoreline next to an answer with a formula, a table and a page reference](docs/images/equation-en.png)](docs/images/equation-en.png) |

## Language

In the library sidebar, choose **Language** or **语言**. From the reader, choose **RPDF → Language** in the menu bar. Choose **System**, **简体中文** or **English**. System uses Simplified Chinese for Chinese systems and English otherwise. You can switch while reading and the setting persists across launches.

Changing the interface language leaves the original documents, saved titles, groups, notes and translation target untouched. AI answers default to the selected interface language. To choose a translation target, open **Translate** in the right sidebar.

## Reading and annotating

Drag the divider beside the library sidebar to adjust its width. RPDF remembers the width for the next launch.

| Action | Shortcut |
| --- | --- |
| Import PDFs into the selected group | ⌘O |
| Import a folder and its subfolders | ⇧⌘O |
| Search the library / find text in a document | ⌘K / ⌘F |
| Switch between library and reader | ⌘B |
| Toggle pages / inspector | ⌘1 / ⌘2 |
| Focus mode / fit width / go to page | ⇧⌘F / ⌘0 / ⌘L |
| Highlight selected text or toggle the highlighter | ⇧⌘H |
| Create a note / save a note | ⌘N / ⌘Return |
| Translate a PDF | ⇧⌘D |
| Translate selected text / open chat | ⇧⌘T / ⌘J |
| Configure AI / export an annotated copy | ⌘, / ⇧⌘E |

- Drag a document onto a group or right-click it to choose several groups. Removing a group keeps its documents and moves its subgroups up one level.
- [Select text and choose a color](docs/images/highlight-en.png). Right-click any line to remove the entire highlight, including its continuation on another page. Separate highlights stay independent even when their colors match.
- [Add a note](docs/images/note-en.png) with no text selected to annotate the current page. Click an excerpt in **Notes** to jump to the source.
- The demo documents can be removed from the library’s **…** menu. Removing them also removes their annotations.

## Optional AI features

Open **AI Settings** and choose [DeepSeek](https://api-docs.deepseek.com/), [Kimi](https://www.kimi.com/help/kimi-api/api-troubleshooting), [Gemini](https://ai.google.dev/gemini-api/docs/openai), [OpenAI](https://developers.openai.com/api/docs/models/gpt-5.4-mini) or **Custom**. Enter a model ID and your own API key. A connection test sends a short message to the provider. You can disable streaming for servers that only return JSON.

Custom servers must support OpenAI-compatible Chat Completions. Provide an HTTPS base URL or a full endpoint ending in `/chat/completions`. Local servers may use HTTP on localhost or 127.0.0.1. Leave the key blank only if the server allows it.

- **Chat** sends the requested text, your question and excerpts of up to three recent exchanges from that document and endpoint. Documents exceeding about 65,000 characters are sampled. The panel reports the scope. Click a page reference to verify an answer against the PDF.
- **Selection translation** sends your selection and translation instructions. Auto-translate is off by default. When enabled, the translation floats next to your selection and follows it as you scroll. Press Esc to dismiss. There is a 16,000-character limit per selection.
- **Local rendering** supports Markdown, tables, code and LaTeX formulas. Text-based chat and selection translation need a text layer. For scans, try full translation in Vision mode. Graphs and formulas embedded as images cannot be reliably extracted. Use the current page or selected text for encrypted PDFs after unlocking.

Online requests may incur charges. Only send content you are authorized to share with the configured provider.

## Local data

RPDF copies imported PDFs to `~/Library/Application Support/ZhiJianReader/Documents/`. The parent folder contains `Library.json` for metadata, reading positions and annotations, and `AI.json` for provider settings. The `Translations/` subfolder holds the local translation cache, glossary, figures and generated editions. The folder name preserves compatibility with ZhiJian. Quit the app and back up the entire folder. Changes to the original PDF do not sync automatically.

API keys are stored in macOS Keychain. The app does not add encryption to the library files or save PDF passwords. Chat history lasts for the current session.

## Build from source

Use a Mac with Swift 6 and the macOS 15 SDK. The repository includes the sample documents, renderer and fonts.

```sh
git clone https://github.com/yiyabo/RPDF.git
cd RPDF
./build.sh
open build/RPDF.app
```

The script builds for the host architecture and applies an ad hoc signature. Pass a fresh output path ending in `.app` as the first argument to override the destination.

Use `RPDF_TEST_CLEAN_TEX=1 ./test-translation.sh` with Node.js and internet access to test setup in an isolated library, including cancellation and checksum failure. Run `./test-translation.sh` with Node.js and XeLaTeX installed to check page caching, pause and resume, compilation and both reading modes with local fixtures. Run `./test-folders.sh` to check folder imports, duplicate handling and restoration after restart. Run `./test.sh` in a graphical macOS session to test the library, reader, annotations and language switching. Run `./test-ai.sh` with Node.js installed to test the local loopback fixture, translation, math rendering and temporary Keychain credentials. The checks use a separate library. Keep the test window in front during the interaction tests. Release builds exclude test entry points.

## License

RPDF is licensed under the [MIT License](LICENSE).

RPDF bundles [KaTeX](Resources/Typeset/KaTeX-LICENSE.txt) and [Markdown-it](Resources/Typeset/MarkdownIt-LICENSE.txt). See [third-party notices](THIRD_PARTY_NOTICES.txt).

## Community

[LINUX DO](https://linux.do/)
