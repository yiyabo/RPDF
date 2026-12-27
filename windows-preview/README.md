# RPDF · Windows native preview

这是独立的 Windows x64 试验版。解压后启动 **RPDF.Native.exe**，请保留整个文件夹。预览使用 Win32、GDI+ 和系统 PDF 渲染器。初次使用可试读三篇内置文档。已有文库按只读方式打开，搜索、星标筛选、分组、侧栏拖动和列表切换可用。打开本地 PDF 不会自动导入。翻译、标注、AI 和管理文库请切换到 **RPDF.exe** 完整版，它会按原流程导入文档并保存数据。预览不显示或修改 RPDF 的已有标注，预览页码仅在本次会话中保留。

This experimental Windows x64 build runs from an extracted folder. Keep the two executables and assets together. Run **RPDF.Native.exe** to preview documents. **RPDF.exe** is the full WebView2 reader and can import files, save progress and manage annotations. The native view reads a snapshot of the existing desktop library at startup. It never writes to that library. An empty profile shows three examples. Local files opened in preview stay outside the library. Only view preferences are saved to RPDF-Native-Preview.ini under LocalAppData.

| 操作 / Action | 快捷键 / Shortcut |
| --- | --- |
| 打开多个文件 / Open files | Ctrl+O or drag PDFs |
| 文库搜索 / Search the library | Ctrl+K, Enter |
| 翻页 / Turn page | ← → or Page Up / Page Down |
| 缩放 / Zoom, reset | Ctrl + wheel, Ctrl+0 |
| 平移 / Pan a zoomed page | Drag |
| 切换、关闭标签 / Change or close tabs | Ctrl+Tab, F6, Ctrl+W |
| 返回文库 / Library | Esc, Ctrl+B |

The tab strip holds paths and view state. Only the active page is retained as an image. Opening a protected or unsupported file may require the full reader. Preview has no text selection, AI, annotation overlay or continuous scroll yet. Use trusted PDFs for this unsigned test build.

## Development

Run build.cmd on Windows with the x64 Visual C++ tools and Windows SDK. The build folder contains the standalone preview. Place the complete desktop build alongside it for handoff. The Windows-only workflow checks the UI and records private working set and commit for the whole process tree on a disposable desktop. It compares small and 155-entry libraries made from the same examples, then opens ten separately named copies of the three samples and visits every tab. No telemetry or test automation entry point is compiled into the reader.
