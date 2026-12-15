#if CHECK
import AppKit
import WebKit
import PDFKit

@MainActor
func checkLanguage(_ a:AppDelegate,_ tmp:URL,restore:Bool) async {
    let r = a.reader!, ai = r.assistant, w = a.window!
    var failures = 0
    func verify(_ yes:Bool,_ message:String) {
        print(yes ? "PASS" : "FAIL",message)
        if !yes { failures += 1 }
        fflush(stdout)
    }
    defer {
        print("Language failures",failures)
        try? String(failures).write(to:tmp.appendingPathComponent("failures"),atomically:true,encoding:.utf8)
        NSApp.terminate(nil)
    }
    func pause(_ milliseconds:UInt64 = 400) async { try? await Task.sleep(nanoseconds:milliseconds*1_000_000) }
    func checkMenu(_ title:String)->Bool { NSApp.mainMenu?.items.contains(where:{$0.submenu?.title==title}) == true }
    func web(_ v:NSView)->WKWebView? {
        if let web = v as? WKWebView { return web }
        for child in v.subviews { if let found = web(child) { return found } }
        return nil
    }
    guard let id = r.activeID else { verify(false,"sample document");return }
    if restore {
        verify(r.language == .english && tr("语言") == "Language","restore interface preference across launches")
        verify(checkMenu("File"),"restore native menu language")
        return
    }
    let original = r.language
    let localeURL = Bundle.main.url(forResource:"en",withExtension:"lproj")!.appendingPathComponent("Interface.strings")
    let zhURL = Bundle.main.url(forResource:"zh-Hans",withExtension:"lproj")!.appendingPathComponent("Interface.strings")
    func catalog(_ url:URL)->[String:String] {
        guard let data = try? Data(contentsOf:url) else { return [:] }
        return (try? PropertyListSerialization.propertyList(from:data,format:nil)) as? [String:String] ?? [:]
    }
    let zh = catalog(zhURL), en = catalog(localeURL)
    verify(en.count>220 && Set(en.keys)==Set(zh.keys) && !en.values.contains(""),"both catalogs are complete")
    let originalPrefs = ai.prefs
    let files = r.shelf.books.map(\.title), groups = r.shelf.folders.map(\.name)
    if original == .english { verify(tr("全部文档")=="All Documents","English launch") }
    else { verify(tr("全部文档")=="全部文档","Chinese launch") }
    await pause(300)
    snap(a,tmp,"start")
    r.setLanguage(.english)
    await pause()
    verify(checkMenu("File") && tr("移除高亮")=="Remove highlight","English native menu and annotation commands")
    snap(a,tmp,"enhome")
    ai.setting = true
    await pause(520)
    snap(a,tmp,"enmodel")
    ai.setting = false
    await pause(440)
    r.resume(id)
    await pause(760)
    snap(a,tmp,"enreader")
    let oldDoc = r.pdf, oldPage = r.page, oldScale = r.scale, oldPosition = r.position()?.offset
    let marks = r.marks.map(\.id)
    r.setLanguage(.chinese)
    await pause(360)
    verify(checkMenu("文件") && tr("移除高亮")=="移除高亮","Chinese native menu and annotation commands")
    verify(oldDoc === r.pdf && oldPage==r.page && oldScale==r.scale && oldPosition==r.position()?.offset,"reader position stays fixed during a live switch")
    verify(marks == r.marks.map(\.id) && files==r.shelf.books.map(\.title) && groups==r.shelf.folders.map(\.name),"user data is not translated or renamed")
    verify(ai.prefs.language==originalPrefs.language && ai.prefs.selected==originalPrefs.selected && ai.prefs.auto==originalPrefs.auto,"translation preference is independent")
    snap(a,tmp,"zhreader")
    r.setLanguage(.english)
    r.showPanel(.translation)
    await pause()
    snap(a,tmp,"entranslate")
    r.showPanel(.notes)
    if let note = r.marks.first {
        r.edit(note)
        await pause()
        snap(a,tmp,"ennote")
        r.form = nil
    }
    await pause()
    w.setContentSize(NSSize(width:970,height:650))
    r.showPanel(.ask)
    await pause(650)
    snap(a,tmp,"narrow")
    ai.messages = [Exchange(prompt:"How is speed defined?",hint:pageLabel(1),output:"Distance per unit time, \\(v = s/t\\). [Page 1] [第 2 页]",complete:true)]
    await pause(1150)
    if let v = web(w.contentView!) {
        let expr = "Array.from(document.querySelectorAll('.ref')).map(x=>x.textContent).join('|')"
        let refs = try? await v.evaluateJavaScript(expr) as? String
        verify(refs=="Page 1|Page 2","English and Chinese page references work together")
        r.setLanguage(.chinese)
        await pause()
        let localized = try? await v.evaluateJavaScript(expr) as? String
        verify(localized=="第 1 页|第 2 页","live web content language switch")
    } else { verify(false,"WebKit mounted") }
    r.showHome()
    r.setLanguage(.system)
    await pause(650)
    verify(r.language == .system && r.language.code == (Locale.preferredLanguages.first?.hasPrefix("zh")==true ? "zh-Hans" : "en"),"follow system")
    r.setLanguage(.english)
    await pause(200)
}
#endif
