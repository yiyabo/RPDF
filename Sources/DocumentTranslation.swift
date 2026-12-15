import AppKit
import SwiftUI
import PDFKit
import UniformTypeIdentifiers

// One foreground queue for the reader. The job captures a book, model and target
// when it starts, so a later change of tab or book cannot redirect a request.
final class DocumentTranslation: ObservableObject {
    let setup = TypesetterSetup()
    @Published var visible = false
    @Published var mode: TranslationMode = .vision
    @Published var language = "简体中文"
    @Published var terms = ""
    @Published var title = ""
    @Published var total = 0
    @Published var completed = 0
    @Published var busy = false
    @Published var checking = false
    @Published var typesetting = false
    @Published var status = ""
    @Published var edition: TranslationEdition?
    private(set) var folder: URL?
    private struct Options:Codable {
        let mode:TranslationMode
        let language:String
        let terms:String
    }
    private var generation = UUID()
    private var task: Task<Void,Never>?
    private var inspectTask: Task<Void,Never>?
    private var book: UUID?
    private var initialPage = 1
    private var viewer: NSWindow?
    var canOpenText: Bool {
        guard let folder else {return false}
        return FileManager.default.fileExists(atPath:folder.appendingPathComponent("Translation.txt").path)
    }
    var hasCache: Bool { total > 0 && completed == total }
    var output: URL? { folder?.appendingPathComponent("edition") }

    static func directory(storage:Storage,id:UUID) -> URL {
        storage.folder.appendingPathComponent("Translations",isDirectory:true).appendingPathComponent(id.uuidString,isDirectory:true)
    }
    @MainActor func show(_ reader:Reader) {
        if !busy {
            guard !reader.home, let active = reader.active, !reader.locked, let doc = reader.pdf, !doc.isEncrypted else {
                reader.notice = Notice(message:tr("请打开未加密的 PDF 后使用全文翻译。","Open an unencrypted PDF first."))
                return
            }
            setup.check()
            if book != active.id {
                terms = ""
                let model = reader.assistant.prefs.current
                mode = (model.vendor == .deepseek && model.model == "deepseek-flash") || [.gemini,.openai].contains(model.vendor) ? .vision : .text
            }
            title = active.title; book = active.id; total = doc.pageCount
            language = reader.assistant.prefs.language
            let file = Self.directory(storage:reader.storage,id:active.id).appendingPathComponent("options.json")
            if let data = try? Data(contentsOf:file), let saved = try? JSONDecoder().decode(Options.self,from:data) {
                language = saved.language; mode = saved.mode; terms = saved.terms
            }
            initialPage = reader.page+1
            inspect(reader)
        }
        visible = true
    }
    @MainActor func inspect(_ reader:Reader) {
        guard !busy, let id = book else { return }
        inspectTask?.cancel()
        let ticket = UUID(); generation = ticket
        status = ""; completed = 0; edition = nil; folder = nil; checking = true
        let profile = reader.assistant.prefs.current
        let source = reader.storage.url(id)
        let root = Self.directory(storage:reader.storage,id:id)
        let mode = self.mode, language = self.language, terms = self.terms.clean, count = total
        inspectTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds:140_000_000)
            guard !Task.isCancelled else {return}
            do {
                let (path,existing,product) = try await Task.detached(priority:.utility) {
                    let local = Connection(profile:profile,url:try profile.destination(),key:"")
                    let engine = TranslationEngine(connection:local,mode:mode,language:language,terms:terms)
                    let path = root.appendingPathComponent(try engine.cacheName(for:source),isDirectory:true)
                    var existing = 0
                    if FileManager.default.fileExists(atPath:path.path), count > 0 {
                        for n in 1...count where TranslationEngine.cached(path,n) != nil { existing += 1 }
                    }
                    return (path, existing, TranslationEdition.load(path.appendingPathComponent("edition")))
                }.value
                guard let self, self.generation == ticket else {return}
                self.folder = path; self.completed = existing; self.edition = product
                self.checking = false
            } catch {
                guard let self, self.generation == ticket else {return}
                self.checking = false; self.status = error.localizedDescription
            }
        }
    }
    @MainActor func start(_ r:Reader) {
        guard !checking,!busy,!setup.working,let folder,let id=book,let current=r.active,current.id==id else {return}
        do {
            let profile = r.assistant.prefs.current
            let client = hasCache ? Connection(profile:profile,url:try profile.destination(),key:"") : try r.assistant.connection(profile)
            let engine = TranslationEngine(connection:client,mode:mode,language:language,terms:terms.clean)
            let source = r.storage.url(id), start = initialPage
            let root = folder.deletingLastPathComponent()
            try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            let options = Options(mode:mode,language:language,terms:terms.clean)
            try JSONEncoder().encode(options).write(to:root.appendingPathComponent("options.json"),options:.atomic)
            let ticket = UUID()
            generation = ticket; busy = true; status = ""; typesetting = false
            task = Task { [weak self] in
                guard let self else {return}
                let work = Task.detached(priority:.userInitiated) { [weak self] () throws -> TranslationEdition in
                    guard folder.lastPathComponent == (try engine.cacheName(for:source)) else {
                        throw AIError(tr("文档或模型已改变，请重新打开全文翻译。","Document or model changed. Reopen full translation."))
                    }
                    let pages = try await engine.translate(source,folder:folder,start:start) { [weak self] done,total,_ in
                        Task { @MainActor in
                            guard let self,self.generation == ticket,self.busy else {return}
                            self.completed = done
                            self.typesetting = done == total
                        }
                    }
                    try Task.checkCancellation()
                    return try TranslationExport.export(source:source,pages:pages,language:engine.language,into:folder)
                }
                do {
                    let result = try await withTaskCancellationHandler(operation:{try await work.value},onCancel:{work.cancel()})
                    guard self.generation == ticket else {return}
                    self.edition = result; self.completed = self.total; self.status = ""
                } catch {
                    guard self.generation == ticket else {return}
                    self.status = Task.isCancelled ? tr("已暂停。完成的页面已保存在本机。","Paused. Completed pages are saved locally.") : error.localizedDescription
                }
                if self.generation == ticket { self.busy = false; self.task = nil; self.typesetting = false }
            }
        } catch { status = error.localizedDescription }
    }
    func stop() { task?.cancel() }
    func forget(_ ids:[UUID],storage:Storage) {
        for id in ids {
            let dir = Self.directory(storage:storage,id:id)
            var pending: Task<Void,Never>?
            if id == book {
                generation = UUID(); inspectTask?.cancel()
                pending = task; stop(); task = nil
                visible = false; busy = false; book = nil; folder = nil; edition = nil
            }
            if let pending {
                Task { await pending.value; try? FileManager.default.removeItem(at:dir) }
            } else { try? FileManager.default.removeItem(at:dir) }
        }
    }

    @MainActor func preview(parallel:Bool) {
        guard let output,let edition else {return}
        let n = min(initialPage,edition.starts.count)
        guard n>0 else {return}
        let win = NSWindow(contentRect:NSRect(x:0,y:0,width:1220,height:825),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        win.title = title+"   ·   "+language
        win.isReleasedWhenClosed = false
        let page = edition.starts[n-1]-1
        win.contentView = NSHostingView(rootView:TranslationPreview(folder:output,title:title,parallel:parallel,initial:page))
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x:0,y:0,width:1310,height:900)
        win.setContentSize(NSSize(width:min(1230,screen.width-40),height:min(850,screen.height-72)))
        win.minSize = NSSize(width:680,height:480); win.center()
        viewer?.close(); viewer = win
        visible = false
        DispatchQueue.main.asyncAfter(deadline:.now()+0.18) {win.makeKeyAndOrderFront(nil)}
    }
}

struct TranslationAction: View {
    @ObservedObject var reader: Reader
    @ObservedObject var job: DocumentTranslation
    var compact = false
    var body: some View {
        let label = job.busy ? tr("翻译中","Translating")+" \(job.completed)/\(job.total)" : tr("全文翻译","Translate PDF")
        if compact {
            Glyph("doc.text.magnifyingglass",label,active:job.busy,size:16) { job.show(reader) }
        } else {
            Button {job.show(reader)} label: {
                HStack(spacing:8) {
                    Image(systemName:"doc.text.magnifyingglass")
                    Text(label).fontWeight(.medium)
                    Spacer()
                    if job.busy { ProgressView().controlSize(.small) }
                    else { Text("LaTeX").font(.system(size:12,design:.serif)).foregroundStyle(Color.muted) }
                    Image(systemName:"chevron.right").font(.caption)
                }.foregroundStyle(Color.pine).padding(.horizontal,13).frame(height:36)
                    .background(Color.pine.opacity(0.06),in:RoundedRectangle(cornerRadius:9))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.horizontal,16).padding(.top,4)
        }
    }
}

struct TranslationSheet: View {
    @ObservedObject var reader: Reader
    @ObservedObject var job: DocumentTranslation
    var body: some View {
        Color.clear.sheet(isPresented:$job.visible) {
            TranslationOptions(reader:reader,job:job,setup:job.setup).tint(Color.pine)
        }
    }
}

struct TranslationOptions: View {
    @ObservedObject var reader: Reader
    @ObservedObject var job: DocumentTranslation
    @ObservedObject var setup: TypesetterSetup
    private var actionName: String {
        if job.hasCache {return tr("仅重新排版","Rebuild locally")}
        return job.completed > 0 ? tr("继续翻译","Resume") : tr("开始翻译","Translate")
    }
    var body: some View {
        VStack(alignment:.leading,spacing:17) {
            HStack(spacing:12) {
                Image(systemName:"doc.text.magnifyingglass").font(.system(size:25,weight:.regular))
                    .foregroundStyle(Color.pine).frame(width:48,height:48).background(Color(0xE6F1EC),in:RoundedRectangle(cornerRadius:12))
                VStack(alignment:.leading,spacing:4) {
                    Text(tr("全文翻译","Translate PDF")).font(.system(size:20,weight:.semibold))
                    Text(job.title+"  ·  "+pageCountLabel(job.total)).lineLimit(1).truncationMode(.middle).foregroundStyle(Color.muted)
                }
                Spacer()
                Button {job.visible=false} label:{ Image(systemName:"xmark").frame(width:25,height:25) }
                    .buttonStyle(.plain).keyboardShortcut(.cancelAction).help(tr("关闭","Close"))
            }
            Divider()
            HStack {
                Text(tr("译为","Translate to")).frame(width:65,alignment:.leading)
                Picker("",selection:$job.language) {
                    ForEach(Assistant.languages,id:\.self){ Text($0).tag($0) }
                }.labelsHidden().frame(width:134)
                Spacer()
                Picker("",selection:$job.mode) {
                    ForEach(TranslationMode.allCases,id:\.self){Text($0.name).tag($0)}
                }.pickerStyle(.segmented).labelsHidden().frame(width:215)
            }.disabled(job.busy)
            HStack {
                Text(tr("术语表","Glossary")).frame(width:65,alignment:.leading)
                TextField(tr("可选，例如 attention = 注意力","Optional, e.g. attention = 注意力"),text:$job.terms)
                    .textFieldStyle(.roundedBorder).controlSize(.large)
            }.disabled(job.busy)
            if !job.busy { TypesetterPanel(setup:setup) }
            VStack(alignment:.leading,spacing:10) {
                HStack {
                    Label(job.checking ? tr("检查本地缓存","Checking local cache") : job.typesetting ? tr("正在用 XeLaTeX 排版","Typesetting with XeLaTeX") : job.busy ? tr("正在翻译","Translating") : job.edition == nil ? (job.completed == 0 ? tr("等待开始","Ready to start") : tr("本地已保存","Saved locally")) : tr("译本已就绪","Ready to read"),systemImage:job.edition == nil ? "doc.on.doc" : "checkmark.circle.fill")
                        .fontWeight(.medium).foregroundStyle(Color.pine)
                    Spacer()
                    Text("\(job.completed) / \(job.total)").monospacedDigit()
                }
                ProgressView(value:Double(job.completed),total:Double(max(1,job.total)))
                if let edition = job.edition {
                    Text(tr("译文 \(edition.total) 页  ·  插图 \(edition.figures) 张  ·  独立公式 \(edition.equations) 个","\(edition.total) translated pages  ·  \(edition.figures) figures  ·  \(edition.equations) equations"))
                    if !edition.review.isEmpty {
                        Text(tr("建议对照原页复核","Check the following source pages")+"  "+edition.review.map(String.init).joined(separator:", ")).foregroundStyle(Color(0x95532F)).lineLimit(2)
                    }
                } else {
                    Text(job.mode == .vision ? tr("适合双栏论文与图表。所选模型需要支持图片输入。","Best for columns and figures. Requires image input support.") : tr("仅翻译文字层，不处理图片或扫描件。","Uses the text layer only. Figures and scans are excluded."))
                }
            }.font(.system(size:12.5)).padding(15).background(Color(0xEFF5F1),in:RoundedRectangle(cornerRadius:12))
            Group {
                if job.hasCache {
                    Text(tr("译文已保存在本机。重新排版不会调用模型。","Saved locally. Rebuilding makes no API requests."))
                } else if !reader.assistant.prefs.configured {
                    Text(tr("请先设置翻译模型和 API 密钥。","Set up your model and API key to translate."))
                } else {
                    let model = reader.assistant.prefs.current
                    let payload = job.mode == .vision ? tr("每页图像和文字","page images and text") : tr("每页文字","page text")
                    Text(tr("开始后将把\(payload)和术语表发送给 \(model.vendor.label)（\(model.model)），按 API 用量计费。仅补译未完成的页面。","Sends \(payload) and glossary to \(model.vendor.label) (\(model.model)). Usage charges apply. Completed pages are reused."))
                }
            }.font(.system(size:12)).foregroundStyle(Color.muted).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            if !job.status.isEmpty {
                Text(job.status).font(.callout).foregroundStyle(Color(0xAB5435)).lineLimit(3).textSelection(.enabled)
            }
            HStack {
                if job.busy {
                    Button(tr("暂停","Pause")){job.stop()}
                    Spacer()
                    Button(tr("后台继续","Keep working")){job.visible=false}
                } else {
                    if job.canOpenText,let folder=job.folder {
                        Button(tr("查看文件","Show files")) {NSWorkspace.shared.open(folder)}
                    }
                    Spacer()
                    if !job.hasCache && !reader.assistant.prefs.configured {
                        Button(tr("设置模型","Set up model")) {
                            job.visible=false
                            DispatchQueue.main.asyncAfter(deadline:.now()+0.25) { reader.assistant.setting = true }
                        }
                    } else {
                        Button(actionName){job.start(reader)}
                            .disabled(setup.working || (!setup.ready && job.hasCache) || job.checking || job.folder == nil || job.terms.count > 1200)
                    }
                    if job.edition != nil {
                        Button(tr("看译文","Translation")){job.preview(parallel:false)}
                        Button(tr("双语对照","Side by side")){job.preview(parallel:true)}.buttonStyle(.borderedProminent)
                    }
                }
            }.controlSize(.large)
        }.padding(26).frame(width:575).background(Color(0xFCFDFC))
        .onChange(of:setup.ready){_,ready in if ready && !job.busy { job.status = "" } }
        .onChange(of:job.mode){_,_ in job.inspect(reader)}
        .onChange(of:job.language){_,_ in job.inspect(reader)}
        .onChange(of:job.terms){_,text in
            if text.count>1200 {job.terms = String(text.prefix(1200))}
            job.inspect(reader)
        }
    }
}
