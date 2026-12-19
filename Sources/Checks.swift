#if CHECK
import AppKit
import PDFKit

func snap(_ a: AppDelegate, _ dir: URL, _ name:String) {
    let marker = "\(a.window.windowNumber) \(name)"
    try? marker.write(to:dir.appendingPathComponent("stage"),atomically:true,encoding:.utf8)
    if ProcessInfo.processInfo.environment["PAPER_SNAP"]=="1" { Thread.sleep(forTimeInterval:0.25) }
}
func runChecks(_ a:AppDelegate,_ tmp:URL) {
    let r = a.reader!, w = a.window!
    let mode = ProcessInfo.processInfo.environment["PAPER_MODE"] ?? "test"
    var failures = 0
    func verify(_ passed:Bool, _ name:String) {
        print(passed ? "PASS" : "FAIL",name)
        fflush(stdout)
        if !passed { failures += 1 }
    }
    func event(_ type:NSEvent.EventType,_ point:NSPoint) {
        let e = NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:w.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        NSApp.postEvent(e,atStart:false)
    }
    func click(_ x: CGFloat,_ y: CGFloat) {
        let p = NSPoint(x:x,y:w.frame.height-y)
        event(.leftMouseDown,p); event(.leftMouseUp,p)
    }
    func finish() {
        print("Failures",failures)
        try! String(failures).write(to:tmp.appendingPathComponent("failures"),atomically:true,encoding:.utf8)
        NSApp.terminate(nil)
    }
    if mode == "restore" {
        verify(r.active?.sample == false && r.active?.marks.count == 1 && r.page==1,"reopened imported document on saved page")
        verify(r.active?.marks.first?.text=="测试页面" && r.scale==110,"reopened note and zoom")
        verify(r.active?.groups.count==1,"restored group")
        finish()
        return
    }
    NSApp.activate()
    w.makeKeyAndOrderFront(nil)
    print("frame",r.view.frame,"page",r.page,"scale",r.scale, "marks",r.marks.count,"active",NSApp.isActive)
    print("docView",r.view.documentView?.frame as Any, "clip",r.view.documentView?.enclosingScrollView?.contentView.bounds as Any)
    snap(a,tmp,"window")
    if mode == "preview" { finish(); return }
    if mode == "translation" || mode == "translationRestore" {
        Task { @MainActor in await checkTranslation(a,tmp,cachedOnly:mode == "translationRestore") }
        return
    }
    if mode == "folders" || mode == "foldersRestore" {
        Task { @MainActor in await checkFolderImport(a,tmp,restore:mode == "foldersRestore") }
        return
    }
    if mode == "ai" { runAI(a,tmp);return }
    if mode == "language" || mode == "languageRestore" {
        Task { @MainActor in await checkLanguage(a,tmp,restore:mode == "languageRestore") }
        return
    }
    if mode == "marks" { Task { @MainActor in await checkHighlights(a,tmp) }; return }
    if mode == "live" { return }
    if mode == "motion" {
        Task { @MainActor in
            @MainActor func frame(_ name:String,_ delay:UInt64) async {
                try? await Task.sleep(nanoseconds:delay*1_000_000)
                try? "\(w.windowNumber) \(name)".write(to:tmp.appendingPathComponent("stage"),atomically:true,encoding:.utf8)
            }
            await frame("library",300)
            await frame("ready",200)
            click(348,202)
            await frame("early",50)
            await frame("middle",128)
            await frame("late",135)
            await frame("opened",365)
            verify(!r.home,"continue reading")
            await frame("returning",200)
            r.showHome()
            await frame("back",124)
            await frame("home",460)
            verify(r.home,"return to home")
            let book = r.shelf.books[1]
            await frame("second",200)
            r.resume(book.id)
            await frame("switching",135)
            await frame("settled",600)
            verify(!r.home && r.activeID==book.id,"open another book")
            await frame("last",250)
            finish()
        }
        return
    }
    let pdf = r.pdf!
    let id = r.activeID!
    let original = try! Data(contentsOf:r.storage.url(id))
    let localPage = pdf.page(at:0)!
    let s = pdf.findString("鞋底沾满了松针",withOptions:[]).first!
    let ss = s.bounds(for:localPage)
    func point(_ pos:NSPoint)->NSPoint { r.view.convert(r.view.convert(pos,from:localPage),to:nil) }
    let start = point(NSPoint(x:ss.minX+1,y:ss.midY)), end = point(NSPoint(x:ss.maxX-1,y:ss.midY))
    print("selection",start,end)
    verify(r.marks.count==3 && pdf.pageCount==3 && r.shelf.books.count==3,"sample text and annotations")
    var steps = [(Double,()->Void)]()
    func step(_ delay:Double = 0.32,_ body:@escaping ()->Void) { steps.append((delay,body)) }
    step(0.5) { click(348,202) }
    step(0.65) {
    verify(!r.home,"open from the library")
    if r.home { r.resume(id) }
    snap(a,tmp,"reading")
    print("preclick",NSApp.isActive,w.isKeyWindow, w.contentView?.hitTest(start) as Any)
    event(.leftMouseDown,start)
    for i in 1...10 { event(.leftMouseDragged,NSPoint(x:start.x+(end.x-start.x)*CGFloat(i)/10,y:end.y)) }
    event(.leftMouseUp,end)
    }
    step(0.6) {
        print("active",NSApp.isActive,w.isKeyWindow)
        print("selection text", r.selection?.string as Any, r.palette as Any)
        verify(r.palette != nil && r.selection?.string?.contains("松针")==true,"drag text to open palette")
        snap(a,tmp,"palette")
        if let pos = r.palette {
            let p = r.view.convert(NSPoint(x:pos.x-62,y:r.view.bounds.height-pos.y),to:nil)
            event(.leftMouseDown,p);event(.leftMouseUp,p)
        } else { r.view.currentSelection = s; r.highlight(.sky) }
    }
    step {
        verify(r.marks.count==4 && r.marks.contains(where:{$0.quote.contains("松针")}),"new highlight by palette click")
        let target = point(NSPoint(x:ss.midX,y:ss.midY))
        event(.leftMouseDown,target)
        event(.leftMouseUp,target)
    }
    step(0.42) {
        if case .note(let m) = r.form {
            verify(m.quote.contains("松针"),"click highlight to edit")
        } else { verify(false,"click highlight to edit") }
        r.form = nil
    }
    step(0.40) {
        if var n = r.marks.first(where:{$0.quote.contains("松针")}) {
            n.text = "高亮批注测试"; n.tint = .rose
            r.commit(n)
        }
        let n = Mark(page:0,text:"页面批注",tint:.jade)
        r.commit(n)
        let saved = try! r.storage.load()
        verify(saved.books[0].marks.count==5 && saved.books[0].marks.contains(where:{$0.text=="高亮批注测试" && $0.tint == .rose}),"edit highlight and add page note")
        let export = tmp.appendingPathComponent("export.pdf")
        try! pdf.dataRepresentation()!.write(to:export)
        let annotations = PDFDocument(url:export)!.page(at:0)!.annotations
        verify(annotations.contains(where:{$0.contents=="高亮批注测试"}) && annotations.contains(where:{$0.contents=="页面批注"}),"PDFKit annotation export")
        for m in r.marks where !m.text.isEmpty && (m.text=="高亮批注测试" || m.text=="页面批注") { r.remove(.mark(m)) }
        verify(r.marks.count==3 && (try! Data(contentsOf:r.storage.url(id))) == original,"delete annotations, source unchanged")
        r.go(2)
    }
    step {
        verify(r.page==2,"jump to page 3")
        r.jump(r.marks.last!)
    }
    step {
        verify(r.page==1,"navigate to annotation")
        let offset = r.position()?.offset ?? -1
        r.zoom(1.46)
        verify(r.page==1 && abs(offset-(r.position()?.offset ?? 0))<0.02,"hold reading position when zooming")
        r.showSearch()
        r.term = "石头"
        r.find()
    }
    step(0.8) {
        print("search",r.hits.count,r.searching)
        verify(r.hits.count>=2 && !r.searching,"document search")
        r.showHit(1)
        verify(r.hit==1,"next search result")
        r.closeSearch()
        r.go(0)
        r.zoom(1.1)
    }
    step {
        verify(r.scale==110,"zoom")
        r.zoom(nil,auto:true)
        r.go(0)
        r.annotating = true; r.view.currentSelection = s
    }
    step {
        verify(r.marks.count==4,"continuous highlighter")
        if let extra = r.marks.first(where:{$0.quote.contains("松针")}) { r.remove(.mark(extra)) }
        r.annotating = false
        r.go(0)
        let sel = pdf.findString("半山有一座只剩下石基的亭子",withOptions:[]).first!
        r.view.currentSelection = sel
        r.note()
    }
    step(0.55) {
        verify(w.attachedSheet != nil,"present annotation editor")
        snap(a,tmp,"note")
        r.form = nil
    }
    step(0.45) {
        let span = pdf.selection(from:localPage,at:NSPoint(x:55,y:418),to:localPage,at:NSPoint(x:215,y:371))
        if let span, let m = Mark.make(span,in:pdf,tint:.honey) { verify(m.lines.count>=3,"multi-line selection") }
        else { verify(false,"multi-line selection") }
        click(w.frame.width-66,28)
    }
    step {
        verify(!r.shelf.left && !r.shelf.right,"click toolbar focus")
        if !r.shelf.left { r.toggleFocus() }
        r.panel = .notes
    }
    step {
        snap(a,tmp,"pages")
        w.setContentSize(NSSize(width:940,height:620))
        r.panel = .ask
    }
    step(0.6) {
        snap(a,tmp,"narrow")
        r.toggleFocus()
    }
    step(0.5) {
        verify(!r.shelf.left && !r.shelf.right && r.view.bounds.width>900,"focus mode")
        verify((r.position()?.offset ?? 1)<0.01,"retain first line on resize")
        snap(a,tmp,"focus")
        r.toggleFocus()
        w.setContentSize(NSSize(width:1250,height:852))
        r.filter = .all
        r.storeGroup(nil,name:"新分组",color:3,assign:id)
        verify(r.books.first?.id==id && r.books.count==1,"add document to a newly created group")
        r.remove(.group(r.shelf.folders.last!))
        r.storeGroup(nil,name:"测试分组",color:3)
        r.accept([Bundle.main.url(forResource:"Space",withExtension:"pdf")!])
    }
    step(0.9) {
        verify(r.active?.sample==false && r.active?.groups.count==1 && r.shelf.books.count==4 && r.books.count==1,"import into new group")
        let bid = r.activeID!
        r.toggleStar(bid)
        r.toggleFolder(r.shelf.folders[0].id,book:bid)
        verify(r.active?.groups.count==2 && r.active?.star==true,"star and multiple groups")
        r.remove(.group(r.shelf.folders.last!))
        verify(r.active?.groups.count==1 && r.shelf.books.count==4,"remove group preserves documents")
        r.accept([Bundle.main.url(forResource:"Space",withExtension:"pdf")!])
    }
    step(0.7) {
        verify(r.shelf.books.count==4,"deduplicate identical file")
        r.fitPage()
        if let p = r.view.currentPage {
            verify(r.view.convert(p.bounds(for:.cropBox),from:p).height<=r.view.bounds.height,"fit page")
        }
        r.zoom(1.1)
        r.go(1)
        r.commit(Mark(page:1,text:"测试页面",tint:.jade))
    }
    step(0.4) {
        r.remember(); r.save()
        verify(r.page==1 && r.active?.page==1,"saved current page")
        finish()
    }
    func next() {
        guard !steps.isEmpty else { return }
        let (delay,work) = steps.removeFirst()
        DispatchQueue.main.asyncAfter(deadline:.now()+delay) { work(); next() }
    }
    next()
}
#endif
