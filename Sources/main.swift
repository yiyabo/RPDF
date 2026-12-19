import AppKit
import SwiftUI
import PDFKit

final class CommandItem: NSMenuItem {
    let perform: () -> Void
    init(_ title: String, _ key: String, _ flags: NSEvent.ModifierFlags, _ action: @escaping ()->Void) {
        perform = action
        super.init(title:title,action:#selector(run),keyEquivalent:key)
        target = self
        keyEquivalentModifierMask = flags
    }
    @objc private func run() { perform() }
    required init(coder:NSCoder) { fatalError() }
}
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    var reader: Reader!
    var pending = [URL]()
    var keyMonitor: Any?
    func applicationDidFinishLaunching(_ notification:Notification) {
        NSApp.appearance = NSAppearance(named:.aqua)
        #if CHECK
        guard let path = ProcessInfo.processInfo.environment["PAPER_TEST"] else { NSApp.terminate(nil); return }
        if ProcessInfo.processInfo.environment["PAPER_MODE"] != "languageRestore" {
            let language = ProcessInfo.processInfo.environment["PAPER_LANGUAGE"] ?? "zh-Hans"
            UserDefaults.standard.set(language,forKey:InterfaceLanguage.key)
        }
        let tmp = URL(fileURLWithPath:path,isDirectory:true)
        reader = Reader(storage:Storage(at:tmp))
        #else
        reader = Reader()
        #endif
        let r = reader!
        r.refreshMenus = { [weak self, weak r] in
            guard let r else { return }
            self?.installMenu(r)
        }
        installMenu(r)
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x:0,y:0,width:1440,height:900)
        let w = min(1310,screen.width-50), h = min(860,screen.height-46)
        let win = NSWindow(contentRect:NSRect(x:0,y:0,width:w,height:h),
                           styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],
                           backing:.buffered,defer:false)
        window = win
        #if CHECK
        if ProcessInfo.processInfo.environment["PAPER_SNAP"]=="1" {
            win.collectionBehavior = [.canJoinAllApplications]
        }
        #endif
        win.title = applicationName
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.titlebarSeparatorStyle = .none
        win.isMovableByWindowBackground = true
        win.isReleasedWhenClosed = false
        win.minSize = NSSize(width:970,height:620)
        win.tabbingMode = .disallowed
        win.delegate = self
        let content = NSHostingView(rootView:Root(r:r))
        content.sizingOptions = []
        win.contentView = content
        win.center()
        #if !CHECK
        win.setFrameAutosaveName("ZhiJianMain")
        #endif
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        if !r.home { win.makeFirstResponder(r.view) }
        moveLights()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { event in
            guard r.form == nil, !r.home, event.window === win else { return event }
            if event.keyCode == 36 && event.modifierFlags.contains(.command) && r.panel == .ask && r.shelf.right {
                r.assistant.ask(r.assistant.draft,scope:r.assistant.scope,reader:r)
                return nil
            }
            if event.keyCode == 53 {
                if r.searchOpen { r.closeSearch(); return nil }
                if r.palette != nil { r.clearSelection(); return nil }
                if r.annotating { r.annotating = false; return nil }
            }
            if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "=" {
                r.zoom(r.view.scaleFactor*1.15); return nil
            }
            return event
        }
        if !pending.isEmpty { r.accept(pending); pending = [] }
        #if CHECK
        DispatchQueue.main.asyncAfter(deadline:.now()+1.25) { runChecks(self,tmp) }
        #endif
    }
    func moveLights() {
        guard let win = window, !win.styleMask.contains(.fullScreen),
              let b = win.standardWindowButton(.closeButton), let strip = b.superview?.superview else { return }
        let center = b.convert(NSPoint(x:b.bounds.midX,y:b.bounds.midY),to:nil)
        let dy = win.frame.height-27-center.y
        if abs(dy)>0.25 && abs(dy)<24 { strip.setFrameOrigin(NSPoint(x:strip.frame.minX,y:strip.frame.minY+dy)) }
    }
    func windowDidResize(_ notification:Notification) { moveLights() }
    func windowDidBecomeKey(_ notification:Notification) { DispatchQueue.main.async { self.moveLights() } }
    func application(_ application:NSApplication,open urls:[URL]) {
        if let reader { window.makeKeyAndOrderFront(nil); reader.accept(urls) }
        else { pending += urls }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool { true }
    func applicationWillTerminate(_ notification:Notification) { reader.remember(); reader.save() }
    func installMenu(_ r:Reader) {
        let bar = NSMenu()
        func menu(_ name:String)->NSMenu {
            let item = NSMenuItem()
            bar.addItem(item)
            let m = NSMenu(title:name)
            item.submenu = m
            return m
        }
        let cmd = NSEvent.ModifierFlags.command, shift: NSEvent.ModifierFlags = [.command,.shift]
        func add(_ m:NSMenu,_ title:String,_ key:String,_ flags:NSEvent.ModifierFlags = .command,_ fn:@escaping ()->Void) {
            m.addItem(CommandItem(title,key,flags) {
                guard r.form == nil, self.window.attachedSheet == nil else { return }
                if r.home && !["o","k","b",",","n"].contains(key) { return }
                if r.home && key=="n" && !flags.contains(.shift) { return }
                fn()
            })
        }
        let app = menu(applicationName)
        app.addItem(withTitle:tr("关于\(applicationName)","About \(applicationName)"),action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        let languages = NSMenu()
        for language in InterfaceLanguage.allCases {
            let item = CommandItem(language.title,"",[]) { [weak r] in
                DispatchQueue.main.async { r?.setLanguage(language) }
            }
            item.state = language==r.language ? .on : .off
            languages.addItem(item)
        }
        let languageItem = NSMenuItem(title:tr("语言"),action:nil,keyEquivalent:"")
        languageItem.submenu = languages
        app.addItem(languageItem)
        add(app,tr("AI 模型设置…"),",") { r.assistant.setting = true }
        app.addItem(.separator())
        app.addItem(withTitle:tr("隐藏\(applicationName)","Hide \(applicationName)"),action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(withTitle:tr("退出\(applicationName)","Quit \(applicationName)"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let file = menu(tr("文件"))
        add(file,tr("导入 PDF…"),"o") { r.pickFiles() }
        add(file,tr("导入文件夹…","Import Folder…"),"o",shift) { r.pickFiles(foldersOnly:true) }
        add(file,tr("新建分组…"),"n",shift) { r.form = .group(nil) }
        file.addItem(.separator())
        add(file,tr("导出含标注的 PDF…"),"e",shift) { r.export() }
        file.addItem(.separator())
        file.addItem(withTitle:tr("关闭窗口"),action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        let edit = menu(tr("编辑"))
        edit.addItem(withTitle:tr("撤销"),action:Selector(("undo:")),keyEquivalent:"z")
        edit.addItem(withTitle:tr("重做"),action:Selector(("redo:")),keyEquivalent:"Z")
        edit.addItem(.separator())
        for (title,selector,key) in [(tr("剪切"),"cut:","x"),(tr("拷贝"),"copy:","c"),(tr("粘贴"),"paste:","v"),(tr("全选"),"selectAll:","a")] {
            edit.addItem(withTitle:title,action:Selector((selector)),keyEquivalent:key)
        }
        edit.addItem(.separator())
        add(edit,tr("在文档中查找…"),"f") { r.showSearch() }
        add(edit,tr("查找下一个"),"g") { r.showHit(1) }
        add(edit,tr("搜索文库…"),"k") { r.showHome(); DispatchQueue.main.asyncAfter(deadline:.now()+0.12) { r.focusLibrary += 1 } }
        let view = menu(tr("阅读"))
        add(view,tr("文库与阅读切换"),"b") { if r.home { if let id = r.activeID { r.resume(id) } } else { r.showHome() } }
        add(view,tr("显示或隐藏页面"),"1") { r.shelf.left.toggle(); r.saveLater() }
        add(view,tr("显示或隐藏右侧栏"),"2") { r.shelf.right.toggle(); r.saveLater() }
        add(view,tr("AI 问答"),"j") { r.showPanel(.ask) }
        add(view,tr("全文翻译…","Translate PDF…"),"d",shift) { Task { @MainActor in r.translation.show(r) } }
        add(view,tr("翻译选文"),"t",shift) { r.translateSelection() }
        add(view,tr("专注阅读"),"f",shift) { r.toggleFocus() }
        view.addItem(.separator())
        add(view,tr("上一页"),String(UnicodeScalar(NSLeftArrowFunctionKey)!)) { r.go(r.page-1) }
        add(view,tr("下一页"),String(UnicodeScalar(NSRightArrowFunctionKey)!)) { r.go(r.page+1) }
        add(view,tr("前往页码…"),"l") { r.focusPage += 1 }
        view.addItem(.separator())
        add(view,tr("适合宽度"),"0") { r.zoom(nil) }
        add(view,tr("放大"),"+") { r.zoom(r.view.scaleFactor*1.15) }
        add(view,tr("缩小"),"-") { r.zoom(r.view.scaleFactor/1.15) }
        let notes = menu(tr("标注"))
        add(notes,tr("高亮选文或切换连续高亮"),"h",shift) { r.highlight(r.tint) }
        add(notes,tr("写批注…"),"n",cmd) { r.note() }
        let windows = menu(tr("窗口"))
        windows.addItem(withTitle:tr("最小化"),action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        windows.addItem(withTitle:tr("缩放"),action:#selector(NSWindow.performZoom(_:)),keyEquivalent:"")
        NSApp.windowsMenu = windows
        NSApp.mainMenu = bar
    }
}
let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.regular)
app.delegate = delegate
app.run()
