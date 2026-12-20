import AppKit
import PDFKit
import SwiftUI

final class Reader: NSObject, ObservableObject, PDFDocumentDelegate {
    let storage: Storage
    let assistant: Assistant
    let translation = DocumentTranslation()
    @Published var home = true
    @Published private(set) var language = InterfaceLanguage.current
    var refreshMenus: (() -> Void)?
    func setLanguage(_ language: InterfaceLanguage) {
        guard language != self.language else { return }
        UserDefaults.standard.set(language.rawValue, forKey:InterfaceLanguage.key)
        self.language = language
        refreshMenus?()
    }
    @Published var panel: SidePanel = .ask
    @Published var selectedText = ""
    @Published var sideWidth: CGFloat = 338
    @Published var libraryWidth: CGFloat = {
        let value = UserDefaults.standard.double(forKey:"libraryPaneWidth")
        return value >= 180 && value <= 420 ? CGFloat(value) : 222
    }()
    let view = ReadingPDFView(frame:NSRect(x:0,y:0,width:760,height:700))
    @Published var shelf = Shelf()
    @Published var filter = Filter.all
    @Published var query = ""
    @Published var sortByName = false
    @Published var form: Form?
    @Published var removal: Removal?
    @Published var notice: Notice?
    @Published var importing = 0
    @Published var importSummary: ImportSummary?
    @Published var collapsedGroups = Set<UUID>()
    var pendingImports = [([URL],UUID?,Bool)]()
    @Published var page = 0
    @Published var scale = 100
    @Published var pdf: PDFDocument?
    @Published var annotating = false
    @Published var tint = Tint.honey
    @Published var palette: CGPoint?
    @Published var inline: InlineTranslation?
    var selectionAnchor: SelectionAnchor?
    var followScheduled = false
    @Published var focusedMark: UUID?
    @Published var searchOpen = false
    @Published var term = ""
    @Published var hits = [PDFSelection]()
    @Published var hit = 0
    @Published var searching = false
    @Published var focusLibrary = 0
    @Published var focusSearch = 0
    @Published var focusPage = 0
    @Published var locked = false
    var lastPanels: (Bool,Bool) = (true,true)
    var ready = false
    var activeID: UUID? { shelf.current }
    var active: Book? { shelf.books.first { $0.id == activeID } }
    var books: [Book] {
        let q = query.trimmingCharacters(in:.whitespacesAndNewlines)
        let tree = FolderTree(shelf.folders)
        let list = shelf.books.filter { filter.accepts($0,tree:tree) && (q.isEmpty || $0.title.localizedCaseInsensitiveContains(q)) }
        return sortByName ? list.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending } : list
    }
    var marks: [Mark] { (active?.marks ?? []).sorted {
        if $0.page != $1.page { return $0.page < $1.page }
        return ($0.lines.first?.rect.maxY ?? .infinity) > ($1.lines.first?.rect.maxY ?? .infinity)
    }}
    var items: [UUID:[PDFAnnotation]] = [:]
    var selectionJob: DispatchWorkItem?
    var searchJob: DispatchWorkItem?
    var saveJob: DispatchWorkItem?
    var resizeJob: DispatchWorkItem?
    var clipObserver: NSObjectProtocol?
    var mouseMonitor: Any?
    var changingScale = false
    var restoring = false
    var width: CGFloat = 0
    var maxPageWidth: CGFloat = 560

    init(storage: Storage = Storage()) {
        self.storage = storage
        self.assistant = Assistant(folder:storage.folder)
        super.init()
        view.reader = self
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.displayBox = .cropBox
        view.displaysPageBreaks = true
        view.pageBreakMargins = NSEdgeInsets(top:16,left:10,bottom:16,right:10)
        view.displaysAsBook = false
        view.backgroundColor = NSColor(rgb:0xE9ECEB)
        view.autoScales = false
        view.minScaleFactor = 0.1
        view.maxScaleFactor = 8
        let nc = NotificationCenter.default
        nc.addObserver(self,selector:#selector(onSelection),name:.PDFViewSelectionChanged,object:view)
        nc.addObserver(self,selector:#selector(onScale),name:.PDFViewScaleChanged,object:view)
        nc.addObserver(self,selector:#selector(onPage),name:.PDFViewPageChanged,object:view)
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.leftMouseUp]) { [weak self] event in
            self?.trackClick(event)
            // PDFKit can deliver its final selection change just before mouse-up.
            if let self, event.type == .leftMouseUp, event.window === self.view.window, self.selectionJob != nil {
                self.scheduleSelection(after:0.012)
            }
            return event
        }
        do {
            shelf = try storage.load()
            ready = true
            if let id = shelf.current ?? shelf.books.first?.id { open(id,show:false) }
        } catch {
            notice = Notice(message:tr("文库无法读取，已停止写入以保护数据。\n") + error.localizedDescription)
        }
    }
    func update(_ id: UUID?, _ edit:(inout Book)->Void) {
        if let i = shelf.books.firstIndex(where: { $0.id==id }) { edit(&shelf.books[i]) }
    }
    @discardableResult func save() -> Bool {
        guard ready else { return false }
        saveJob?.cancel()
        do { try storage.save(shelf); return true }
        catch { notice = Notice(message:tr("文库未能保存。\n") + error.localizedDescription); return false }
    }
    func saveLater() {
        saveJob?.cancel()
        let job = DispatchWorkItem { [weak self] in self?.remember(); self?.save() }
        saveJob = job
        DispatchQueue.main.asyncAfter(deadline:.now()+0.55,execute:job)
    }
    func persistLibraryWidth() {
        UserDefaults.standard.set(Double(libraryWidth),forKey:"libraryPaneWidth")
    }
    // Keep the top visible line stable through resizes, including rotated pages.
    func position() -> (page:Int,offset:Double)? {
        guard !restoring, let doc = pdf, !locked, let p = view.currentPage,
              let v = view.documentView, let clip = v.enclosingScrollView?.contentView else { return nil }
        let frame = v.convert(view.convert(p.bounds(for:.cropBox),from:p),from:view)
        let y = v.isFlipped ? clip.bounds.minY - frame.minY : frame.maxY - clip.bounds.maxY
        let index = doc.index(for:p)
        guard index < doc.pageCount else { return nil }
        return (index,max(0,min(1,y/max(1,frame.height))))
    }
    func remember() {
        guard let pos = position() else { return }
        update(activeID) { $0.page = pos.page; $0.offset = pos.offset }
    }
    func showHome() {
        remember(); save(); clearSelection(); closeSearch()
        annotating = false
        home = true
    }
    func resume(_ id: UUID) {
        if activeID == id && pdf != nil {
            home = false
            update(id) { $0.visited = Date() }
            save()
        } else { open(id) }
    }
    func open(_ id: UUID, password: String? = nil, show: Bool = true) {
        guard let next = shelf.books.first(where:{$0.id==id}) else { return }
        guard let d = PDFDocument(url:storage.url(id)) else {
            notice = Notice(message:tr("无法读取《\(next.title)》。请确认文库副本存在且未损坏。","Cannot read “\(next.title)”. The library copy may be missing or damaged.")); return
        }
        if let password, d.isLocked, !d.unlock(withPassword:password) {
            notice = Notice(message:tr("密码不正确，请重新输入。")); return
        }
        remember()
        assistant.useDocument(id)
        if show { home = false }
        restoring = true
        if let o = clipObserver { NotificationCenter.default.removeObserver(o) }
        closeSearch(); clearSelection()
        items.removeAll()
        focusedMark = nil
        annotating = false
        pdf?.delegate = nil
        shelf.current = id
        locked = d.isLocked
        page = next.page
        pdf = d
        if locked {
            view.document = nil
            restoring = false
            save()
            return
        }
        update(id) { $0.pages = d.pageCount; if show { $0.visited = Date() } }
        d.delegate = self
        for m in next.marks { items[m.id] = m.attach(to:d) }
        maxPageWidth = max(1,d.page(at:0)?.bounds(for:.cropBox).width ?? 560)
        if let p = d.page(at:0), p.rotation % 180 != 0 { maxPageWidth = max(1,p.bounds(for:.cropBox).height) }
        view.document = d
        if let clip = view.documentView?.enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            clipObserver = NotificationCenter.default.addObserver(forName:NSView.boundsDidChangeNotification,object:clip,queue:.main) { [weak self] _ in
                guard let self, !self.restoring else { return }
                  self.scheduleSelectionFollow()
                self.saveLater()
            }
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.pdf === d else { return }
            self.adjust(to:next.zoom ?? self.fitScale)
            self.view.layoutDocumentView()
            self.go(next.page,offset:next.offset ?? 0)
            self.restoring = false
            self.onPage()
            self.save()
        }
    }
    func go(_ target: Int, offset: Double = 0) {
        guard let pdf, !locked, let p = pdf.page(at:min(max(target,0),max(0,pdf.pageCount-1))) else { return }
        if !changingScale && !restoring && (palette != nil || inline != nil) { clearSelection() }
        if view.currentPage !== p { view.go(to:p) }
        if let v = view.documentView, let scroll = v.enclosingScrollView {
            let clip = scroll.contentView
            let frame = v.convert(view.convert(p.bounds(for:.cropBox),from:p),from:view)
            var proposal = clip.bounds
            let dy = offset == 0 ? -view.pageBreakMargins.top : offset*frame.height
            proposal.origin.y = v.isFlipped ? frame.minY+dy : frame.maxY-clip.bounds.height-dy
            clip.scroll(to:clip.constrainBoundsRect(proposal).origin)
            scroll.reflectScrolledClipView(clip)
        } else { view.go(to:p) }
        onPage()
    }
    var fitScale: CGFloat {
        let width = max(180,view.bounds.width-68)
        let limit = max(838,maxPageWidth)
        return max(0.10,min(8,(active?.fitWidth == true ? width : min(limit,width))/maxPageWidth))
    }
    func adjust(to value: CGFloat) {
        guard pdf != nil && !locked else { return }
        guard abs(value-view.scaleFactor)>0.0001 else {
            scale = Int((view.scaleFactor*100).rounded())
            return
        }
        let anchor = position()
        changingScale = true
        view.scaleFactor = min(8,max(0.10,value))
        if let anchor {
            view.layoutDocumentView()
            go(anchor.page,offset:anchor.offset)
        }
        scale = Int((view.scaleFactor*100).rounded())
        changingScale = false
    }
    func zoom(_ value: CGFloat?, auto: Bool = false) {
        update(activeID) { $0.zoom = value; $0.fitWidth = !auto && value == nil }
        adjust(to:value ?? fitScale)
        saveLater()
    }
    func fitPage() {
        guard let p = view.currentPage else { return }
        let i = page
        let size = view.convert(p.bounds(for:.cropBox),from:p).size
        let factor = min((view.bounds.width-48)/max(1,size.width),(view.bounds.height-40)/max(1,size.height))
        zoom(view.scaleFactor*factor)
        go(i)
    }
    func resize(_ newWidth: CGFloat) {
        guard abs(width-newWidth)>0.5, newWidth>100 else { return }
        width = newWidth
        resizeJob?.cancel()
        let job = DispatchWorkItem { [weak self] in
            guard let self, self.active?.zoom == nil, !self.locked else { return }
            self.adjust(to:self.fitScale)
        }
        resizeJob = job
        DispatchQueue.main.asyncAfter(deadline:.now()+0.035,execute:job)
    }
    @objc func onScale() {
        guard !changingScale, !restoring, !locked else { return }
        let factor = view.scaleFactor
        scale = Int((factor*100).rounded())
        update(activeID) { $0.zoom = factor }
        saveLater()
    }
    @objc func onPage() {
        guard !restoring, let p = view.currentPage, let doc = pdf else { return }
        let n = doc.index(for:p)
        guard n>=0, n < doc.pageCount else { return }
        if page != n { page = n; update(activeID) { $0.page = n } }
        saveLater()
    }
    func toggleFocus() {
        if shelf.left || shelf.right {
            lastPanels = (shelf.left,shelf.right)
            shelf.left = false; shelf.right = false
        } else { (shelf.left,shelf.right) = lastPanels }
        saveLater()
    }

    // Text selection, annotations and page notes share one document coordinate space.
    var selection: PDFSelection? {
        guard let s = view.currentSelection, !(s.string ?? "").trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return nil }
        return s
    }
    func clearSelection() {
        selectionJob?.cancel(); selectionJob = nil
        selectionAnchor = nil
        hideInline()
        selectedText = ""
        palette = nil
        view.clearSelection()
    }
    @objc func onSelection() {
        selectionJob?.cancel(); selectionJob = nil
        selectionAnchor = nil
        hideInline()
        if selection == nil && !selectedText.isEmpty { selectedText = "" }
        if palette != nil { palette = nil }
        guard !restoring, !locked, view.currentSelection != nil else { return }
        scheduleSelection(after:0.035)
    }
    private func scheduleSelection(after delay:TimeInterval) {
        selectionJob?.cancel()
        let job = DispatchWorkItem { [weak self] in self?.offerSelection() }
        selectionJob = job
        DispatchQueue.main.asyncAfter(deadline:.now()+delay,execute:job)
    }
    func offerSelection() {
        selectionJob = nil
        guard !restoring, !locked else { return }
        if NSEvent.pressedMouseButtons & 1 != 0 { scheduleSelection(after:0.06); return }
        guard !home, form == nil, !assistant.setting, let s = selection, let p = s.pages.last, p.document === pdf else { return }
        if annotating { highlight(tint); return }
        selectedText = s.string?.clean ?? ""
        guard let anchor = SelectionAnchor(s, in:view) else { return }
        selectionAnchor = anchor
        palette = anchor.palette(in:view)
        if assistant.prefs.auto && assistant.prefs.configured {
            let phrase = selectedText
            assistant.scheduleTranslation(phrase) { [weak self] in
                guard let self, self.palette != nil, NSEvent.pressedMouseButtons & 1 == 0, self.assistant.prefs.auto, !self.home, !self.annotating, self.form == nil,
                      !self.assistant.setting, self.selection?.string?.clean == phrase else { return }
                self.translateSelection(automatic:true)
            }
        }
    }
    func showPanel(_ tab: SidePanel) {
        panel = tab; shelf.right = true; saveLater()
    }
    func translateSelection(automatic:Bool = false) {
        let phrase = selection?.string?.clean ?? ""
        let number = selection?.pages.first.flatMap{pdf?.index(for:$0)} ?? page
        if inline != nil && !automatic { expandTranslation(); return }
        if automatic, let s = selection, !phrase.isEmpty, let placement = inlinePlacement(s,phrase:phrase,page:number) {
            inline = placement
        } else {
            palette = nil
            showPanel(.translation)
        }
        if !phrase.isEmpty { assistant.translate(phrase,page:number,automatic:automatic) }
    }
    func askSelected() {
        hideInline()
        palette = nil
        assistant.cancelScheduled()
        showPanel(.ask)
        assistant.scope = .selection
        assistant.ask(tr("请解释选文的含义、关键术语和公式。"),scope:.selection,reader:self)
    }
    func mark(at e:NSEvent) -> Mark? {
        guard e.window === view.window, !home, !locked, let doc = pdf else { return nil }
        let pos = view.convert(e.locationInWindow,from:nil)
        guard view.bounds.contains(pos), let p = view.page(for:pos,nearest:false) else { return nil }
        let at = view.convert(pos,to:p), number = doc.index(for:p)
        // Match actual line rectangles, including on later pages. The union
        // rectangle also contains unmarked text at both ends of the selection.
        return active?.marks.last(where:{ mark in
            if mark.isPageNote { return mark.page == number && items[mark.id]?.first?.bounds.contains(at) == true }
            return mark.lines.contains { $0.page==number && $0.rect.contains(at) }
        })
    }
    func trackClick(_ e: NSEvent) {
        guard e.type == .leftMouseUp, e.clickCount == 1, form == nil, palette == nil,
              let doc = pdf, let m = mark(at:e) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.selection == nil, self.form == nil, doc === self.pdf else { return }
            self.edit(m)
        }
    }
    func selectedMark(_ tint: Tint) -> Mark? {
        guard let pdf, let s = selection else { return nil }
        return Mark.make(s,in:pdf,tint:tint)
    }
    func highlight(_ color: Tint) {
        tint = color
        guard let m = selectedMark(color) else { annotating.toggle(); return }
        commit(m)
    }
    func note() {
        guard pdf != nil, !locked else { return }
        let m = selectedMark(tint) ?? Mark(page:page,tint:tint)
        edit(m)
    }
    func edit(_ mark: Mark) {
        clearSelection()
        form = .note(mark)
    }
    func detach(_ id: UUID) {
        for a in items.removeValue(forKey:id) ?? [] { a.page?.removeAnnotation(a) }
    }
    func commit(_ m: Mark) {
        guard let doc = pdf, !locked else { return }
        clearSelection()
        detach(m.id)
        items[m.id] = m.attach(to:doc)
        update(activeID) { b in b.marks.removeAll { $0.id==m.id }; b.marks.append(m) }
        form = nil
        focusedMark = m.id
        panel = .notes
        view.needsDisplay = true
        save()
    }
    func jump(_ mark: Mark) {
        guard let pdf, let p = pdf.page(at:mark.page) else { return }
        focusedMark = mark.id
        if let first = mark.lines.first {
            let b = p.bounds(for:.cropBox)
            go(mark.page,offset:max(0,(b.maxY-first.rect.maxY-view.bounds.height*0.24/view.scaleFactor)/max(1,b.height)))
            view.go(to:first.rect.insetBy(dx:-8,dy:-8),on:p)
        } else { go(mark.page) }
    }
    func showSearch() {
        guard pdf != nil, !locked else { return }
        if let s = selection?.string, s.count < 150 { term = s }
        clearSelection(); searchOpen = true; focusSearch += 1
    }
    func closeSearch() {
        searchOpen = false; term = ""
        resetMatches()
    }
    func resetMatches() {
        searchJob?.cancel()
        pdf?.cancelFindString()
        hits = []; hit = 0; searching = false
        view.highlightedSelections = nil
    }
    func find() {
        resetMatches()
        let str = term.trimmingCharacters(in:.whitespacesAndNewlines)
        guard searchOpen, !str.isEmpty, let pdf else { return }
        let job = DispatchWorkItem { [weak self] in
            guard let self, self.pdf === pdf else { return }
            self.searching = true
            pdf.beginFindString(str,withOptions:.caseInsensitive)
        }
        searchJob = job
        DispatchQueue.main.asyncAfter(deadline:.now()+0.22,execute:job)
    }
    func didMatchString(_ instance: PDFSelection) {
        guard searchOpen, searching, instance.pages.first?.document === pdf else { return }
        hits.append(instance)
        if hits.count == 1 { showHit(0) }
    }
    func documentDidEndDocumentFind(_ notification: Notification) {
        if notification.object as? PDFDocument === pdf { searching = false }
    }
    func showHit(_ step: Int) {
        guard !hits.isEmpty else { return }
        hit = (hit + step + hits.count) % hits.count
        let s = hits[hit]
        s.color = NSColor(rgb:0xFFBC5A).withAlphaComponent(0.72)
        view.highlightedSelections = [s]
        view.go(to:s)
    }
}
