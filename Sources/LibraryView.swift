import AppKit
import SwiftUI
import PDFKit

struct Glyph: View {
    let symbol: String
    let label: String
    var active = false
    var size: CGFloat = 15
    var perform: ()->Void
    @State private var hover = false
    init(_ symbol: String,_ label: String, active: Bool = false, size: CGFloat = 15, _ perform:@escaping ()->Void) {
        self.symbol = symbol; self.label = label; self.active = active; self.size = size; self.perform = perform
    }
    var body: some View {
        Button(action:perform) {
            Image(systemName:symbol).font(.system(size:size,weight:.medium))
                .foregroundStyle(active ? Color.pine : Color(0x45504F))
                .frame(width:30,height:30)
                .background(active ? Color(0xDBEBE4) : (hover ? Color.black.opacity(0.055) : .clear),in:RoundedRectangle(cornerRadius:7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover{ hover = $0 }.help(label).accessibilityLabel(label)
    }
}
struct VRule: View {
    var body: some View { Color.divider.frame(width:1,height:18).padding(.horizontal,5) }
}
struct Rule: View {
    var body: some View { Color.divider.frame(height:1) }
}
struct PanelLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size:12,weight:.medium)).foregroundStyle(Color.muted)
    }
}
struct Miniature: View {
    let url: URL
    let page: Int
    let width: CGFloat
    let height: CGFloat
    @State private var image: NSImage?
    static let cache = NSCache<NSString,NSImage>()
    static let queue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 2; q.qualityOfService = .userInitiated
        return q
    }()
    var key: NSString { "\(url.lastPathComponent)-\(page)-\(Int(width))" as NSString }
    var body: some View {
        ZStack {
            if let image { Image(nsImage:image).resizable().interpolation(.high).scaledToFit() }
            else { Color.white.overlay(Image(systemName:"doc").foregroundStyle(.quaternary)) }
        }
        .frame(width:width,height:height)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius:3))
        .overlay(RoundedRectangle(cornerRadius:3).stroke(.black.opacity(0.08),lineWidth:0.5))
        .shadow(color:.black.opacity(0.10),radius:2,y:1)
        .task(id:key) {
            Self.cache.countLimit = 140
            if let cached = Self.cache.object(forKey:key) { image = cached; return }
            image = nil
            let page = page, url = url, w = width, h = height
            let pic: NSImage? = await withCheckedContinuation { continuation in
                Self.queue.addOperation {
                    let d = PDFDocument(url:url)
                    let picture = d?.page(at:page)?.thumbnail(of:NSSize(width:w*2,height:h*2),for:.cropBox)
                    continuation.resume(returning:picture)
                }
            }
            if let pic { Self.cache.setObject(pic,forKey:key) }
            if !Task.isCancelled { image = pic }
        }
    }
}
struct BookMenu: View {
    @ObservedObject var r: Reader
    let book: Book
    var body: some View {
        Button(book.star ? tr("取消星标") : tr("加星标"),systemImage:book.star ? "star.slash" : "star") { r.toggleStar(book.id) }
        Menu(tr("添加到分组"),systemImage:"folder") {
            let tree = FolderTree(r.shelf.folders)
            ForEach(tree.rows) { row in
                let group = row.folder
                Toggle(tree.title(group.id),isOn:Binding(get:{ book.groups.contains(group.id) },set:{ _ in r.toggleFolder(group.id,book:book.id) }))
            }
            Divider()
            Button(tr("新建分组…")) { r.form = .group(nil,assign:book.id) }
        }
        Button(tr("重命名…"),systemImage:"pencil") { r.form = .rename(book) }
        if r.activeID == book.id {
            Divider()
            Button(tr("导出含标注的 PDF…"),systemImage:"square.and.arrow.up") { r.export() }.disabled(r.locked)
        }
        Divider()
        Button(tr("从文库移除…"),systemImage:"trash",role:.destructive) { r.removal = .book(book) }
    }
}
struct FilterRow: View {
    @ObservedObject var r: Reader
    let filter: Filter
    let name: String
    let icon: String
    var color: Color?
    var count: Int
    var depth = 0
    var disclosure: (() -> Void)? = nil
    @State var hovering = false
    @State var dropping = false
    var selected: Bool { r.filter == filter }
    var body: some View {
        HStack(spacing:10) {
            Image(systemName:icon).font(.system(size:15,weight:.medium)).frame(width:19).foregroundStyle(color ?? (selected ? Color.pine : Color(0x536160)))
            Text(name).lineLimit(1).font(.system(size:13.5,weight:selected ? .semibold : .regular))
            Spacer()
            Text("\(count)").font(.system(size:12)).monospacedDigit()
                .foregroundStyle(selected ? Color.pine : Color(0x86918E))
        }.padding(.leading,CGFloat(min(depth,5))*14+(disclosure == nil ? 12:22)).padding(.trailing,12).frame(height:36)
        .foregroundStyle(selected ? Color.pine : .ink)
        .background(dropping ? Color(0xC1DFD3) : selected ? Color(0xE0EBE5) : hovering ? .black.opacity(0.04) : Color.clear,
                    in:RoundedRectangle(cornerRadius:8))
        .contentShape(Rectangle())
        .onHover{hovering = $0}
        .onTapGesture { r.filter = filter; r.query = "" }
        .overlay(alignment:.leading) {
            if let disclosure, let id = filter.groupID {
                Button(action:disclosure) {
                    Image(systemName:r.collapsedGroups.contains(id) ? "chevron.right" : "chevron.down")
                        .font(.system(size:9,weight:.semibold)).foregroundStyle(Color.muted)
                        .frame(width:21,height:32).contentShape(Rectangle())
                }.buttonStyle(.plain).padding(.leading,CGFloat(min(depth,5))*14)
                    .accessibilityLabel(tr("展开或折叠","Expand or collapse")+" "+name)
            }
        }
        .dropDestination(for:String.self) { values,_ in
            guard let value = values.first, let id = UUID(uuidString:value), let book = r.shelf.books.first(where:{$0.id==id}) else { return false }
            if let group = filter.groupID, !book.groups.contains(group) { r.toggleFolder(group,book:id) }
            if filter == .starred && !book.star { r.toggleStar(id) }
            return true
        } isTargeted: { dropping = $0 }
    }
}
struct LibraryPane: View {
    @ObservedObject var r: Reader
    var body: some View {
        let tree = FolderTree(r.shelf.folders,collapsed:r.collapsedGroups)
        let counts = tree.counts(r.shelf.books)
        VStack(spacing:0) {
            HStack(spacing:10) {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:45,height:45)
                Text(applicationName).font(.system(size:21,weight:.semibold))
                Spacer()
            }.padding(.horizontal,17).padding(.top,60).padding(.bottom,28)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing:3) {
                        FilterRow(r:r,filter:.all,name:tr("全部文档"),icon:"books.vertical",count:r.shelf.books.count)
                        FilterRow(r:r,filter:.starred,name:tr("星标文档"),icon:"star",count:r.shelf.books.filter(\.star).count)
                        Rule().padding(.horizontal,10).padding(.vertical,15)
                        HStack {
                            PanelLabel(tr("分组"))
                            Spacer()
                            Glyph("plus",tr("新建分组  ⇧⌘N"),size:13) { r.form = .group(nil) }
                        }.padding(.leading,12).padding(.trailing,3)
                        ForEach(tree.rows) { row in
                            let g = row.folder
                            FilterRow(r:r,filter:.group(g.id),name:g.name,icon:"folder.fill",color:g.shade,
                                      count:counts[g.id] ?? 0,depth:row.depth,disclosure:row.hasChildren ? {
                                if r.collapsedGroups.remove(g.id) == nil {
                                    r.collapsedGroups.insert(g.id)
                                    if let current = r.filter.groupID,tree.includes(current,in:g.id) {
                                        r.filter = .group(g.id); r.query = ""
                                    }
                                }
                            } : nil)
                                .id(g.id)
                                .help(tree.title(g.id))
                                .contextMenu {
                                    Button(tr("编辑分组…")) { r.form = .group(g) }
                                    Button(tr("删除分组…"),role:.destructive) { r.removal = .group(g) }
                                }
                        }
                    }
                }.padding(.horizontal,13)
                .onChange(of:r.importSummary?.id) { _,report in
                    if report != nil, let id = r.filter.groupID { proxy.scrollTo(id,anchor:.top) }
                }
            }
            LanguageMenu(r:r)
            Button { r.assistant.setting = true } label: {
                HStack(spacing:10) {
                    Image(systemName:"slider.horizontal.3").font(.system(size:15))
                    Text(tr("AI 模型设置")).fontWeight(.medium)
                    Spacer()
                    Text("⌘,").foregroundStyle(Color.muted)
                }.frame(height:36).foregroundStyle(Color.pine).padding(.horizontal,12).contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.horizontal,14).padding(.bottom,14)
        }.frame(width:r.libraryWidth).background(Color(0xF4F6F3))
    }
}

struct LibraryResizeHandle: View {
    @ObservedObject var reader: Reader
    @State private var start: CGFloat?
    var body: some View {
        Rectangle()
            .fill(.clear)
            .frame(width:8)
            .overlay(Color.divider.frame(width:1))
            .contentShape(Rectangle())
            .onHover { hovering in
                if hovering { NSCursor.resizeLeftRight.set() }
                else { NSCursor.arrow.set() }
            }
            .gesture(
                DragGesture(minimumDistance:1)
                    .onChanged { value in
                        let origin = start ?? reader.libraryWidth
                        start = origin
                        reader.libraryWidth = min(420,max(180,origin+value.translation.width))
                    }
                    .onEnded { _ in
                        reader.persistLibraryWidth()
                        start = nil
                    }
            )
    }
}
