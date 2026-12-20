import SwiftUI

struct Landscape: View {
    var body: some View {
        Canvas { c,size in
            let w = size.width, h = size.height
            let sun = CGRect(x:w*0.777-h*0.105,y:h*0.272,width:h*0.21,height:h*0.21)
            c.fill(Path(ellipseIn:sun),with:.color(Color(0xEF9E6E)))
            for layer in 0..<6 {
                var path = Path()
                let palette = [0xCFDCD1,0xB7CDC2,0x8EAEA5,0x608A84,0x396D69,0x224D4F]
                func level(_ x:CGFloat) -> CGFloat {
                    let f = Double(layer)
                    let t = x/w
                    let wave = sin(t*12.6+f*2.2)*0.104 + cos(t*22.9-f*0.8)*0.043 + sin(t*51.8+f)*0.022
                    let dust = sin(x*0.37+f)*0.004 + cos(x*0.192-f)*0.008+sin(x*0.8+f*2.1)*0.004
                    let bowl = (t-0.70)*(t-0.70)
                    return h*(0.55 + f*0.113 + wave + dust - bowl*(1.3+f*0.63))
                }
                path.move(to:CGPoint(x:0,y:h))
                for x in stride(from:0.0,through:w+1,by:1.0) { path.addLine(to:.init(x:x,y:level(x))) }
                path.addLine(to:CGPoint(x:w,y:h));path.closeSubpath()
                c.fill(path,with:.color(Color(palette[layer])))
                if layer>2 {
                    var trees = Path()
                    for x in stride(from:0.0,through:w,by:1.9) {
                        let y = level(x)
                        let height = (1.0+pow(abs(sin(83.1*x+Double(layer))),5)*3.6)*Double(layer-2)*1.28
                        trees.move(to:.init(x:x-0.14*height,y:y+2))
                        trees.addLine(to:.init(x:x,y:y-height))
                        trees.addLine(to:.init(x:x+0.14*height,y:y+2))
                        trees.closeSubpath()
                    }
                    c.fill(trees,with:.color(Color(palette[layer])))
                }
            }
            for (x,y,a) in [(0.62,0.31,6.0),(0.65,0.25,4.6),(0.666,0.30,3.5),(0.686,0.27,2.6)] {
                let x=w*x, y=h*y
                var bird = Path()
                bird.move(to:.init(x:x-a,y:y-a*0.37))
                bird.addQuadCurve(to:.init(x:x,y:y+a*0.2),control:.init(x:x-a*0.32,y:y-a*0.31))
                bird.addQuadCurve(to:.init(x:x+a,y:y-a*0.5),control:.init(x:x+a*0.3,y:y-a*0.36))
                c.stroke(bird,with:.color(Color(0x3D6159)),lineWidth:0.95)
            }
        }.background(LinearGradient(colors:[Color(0xDAEAE4),Color(0xFDF4DE)],startPoint:.top,endPoint:.bottom))
        .overlay(LinearGradient(stops:[.init(color:Color(0xEDF3EC),location:0.26),.init(color:Color(0xEDF3EC).opacity(0.9),location:0.41),.init(color:Color(0xEDF3EC).opacity(0),location:0.69)],startPoint:.leading,endPoint:.trailing))
        .clipped()
    }
}
struct ResumeCard: View {
    @ObservedObject var r: Reader
    let book: Book
    var body: some View {
        Button { r.resume(book.id) } label: {
            GeometryReader { geo in
                ZStack(alignment:.leading) {
                    Landscape()
                    VStack(alignment:.leading,spacing:12) {
                        Label(tr("继续阅读"),systemImage:"book").font(.system(size:12,weight:.medium)).foregroundStyle(Color.pine)
                        Text(book.title).font(.system(size:23,weight:.semibold)).lineLimit(2).truncationMode(.middle).fixedSize(horizontal:false,vertical:true)
                        HStack(spacing:7) {
                            Text(book.pages>0 ? tr("第 \(book.page+1) / \(book.pages) 页","Page \(book.page+1) of \(book.pages)") : tr("需要密码"))
                            Text("·")
                            Text(noteCountLabel(book.marks.count))
                        }.font(.system(size:12)).foregroundStyle(Color(0x63736D))
                        HStack(spacing:7) {
                            Text(tr("接着读")).font(.system(size:12.5,weight:.medium))
                            Image(systemName:"arrow.right").font(.system(size:11,weight:.semibold))
                        }.padding(.horizontal,15).frame(height:30).foregroundStyle(.white).background(Color.pine,in:Capsule()).padding(.top,4)
                    }.frame(width:geo.size.width*0.48,alignment:.leading).padding(.leading,26)
                }
            }.frame(height:196).clipShape(RoundedRectangle(cornerRadius:16))
        }.buttonStyle(.plain)
    }
}
struct ShelfItem: View {
    @ObservedObject var r: Reader
    let book: Book
    let grid: Bool
    let tree: FolderTree
    @State private var hover = false
    var detail: String {
        let page = book.pages>0 ? pageCountLabel(book.pages) : tr("已加密")
        let group = r.shelf.folders.first { folder in
            guard book.groups.contains(folder.id) else { return false }
            guard let parent = r.filter.groupID else { return true }
            return tree.includes(folder.id,in:parent)
        }?.name
        return [page,group,book.marks.isEmpty ? nil : noteCountLabel(book.marks.count)].compactMap{$0}.joined(separator:"  ·  ")
    }
    var menu: some View {
        Menu { BookMenu(r:r,book:book) } label: { Image(systemName:"ellipsis").frame(width:20,height:22) }
            .menuStyle(.borderlessButton).fixedSize().menuIndicator(.hidden).help(tr("管理文档"))
    }
    var caption: some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:6) {
                if book.star { Image(systemName:"star.fill").font(.caption2).foregroundStyle(Color(0xD9A44E)) }
                Text(book.title).font(.system(size:13.5,weight:.medium)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength:0)
                if grid { menu }
            }
            Text(detail).font(.system(size:11.5)).foregroundStyle(Color.muted).lineLimit(1)
        }
    }
    var body: some View {
        Group {
            if grid {
                VStack(alignment:.leading,spacing:10) {
                    Miniature(url:r.storage.url(book.id),page:0,width:115,height:161).shadow(color:.black.opacity(0.09),radius:6,y:4)
                        .frame(maxWidth:.infinity).frame(height:200)
                        .background(hover ? Color(0xE7EFEA) : Color(0xF1F3F1),in:RoundedRectangle(cornerRadius:12))
                    caption.padding(.horizontal,2)
                }
            } else {
                HStack(spacing:15) {
                    Miniature(url:r.storage.url(book.id),page:0,width:36,height:50)
                    caption
                    Text(book.pages>0 ? pageLabel(book.page+1) : "").font(.system(size:12)).foregroundStyle(Color.muted)
                    menu
                }.padding(.horizontal,12).frame(height:70).background(hover ? Color.fog : .clear,in:RoundedRectangle(cornerRadius:10))
            }
        }.contentShape(Rectangle()).onHover{hover = $0}
            .onTapGesture { r.resume(book.id) }.contextMenu { BookMenu(r:r,book:book) }
            .draggable(book.id.uuidString).help(book.title+tr(" · 拖到分组或右键管理"))
    }
}

struct LibrarySection: Identifiable {
    let id: UUID
    let folder: Grouping?
    let title: String
    let path: String
    let books: [Book]
}

extension Reader {
    func librarySections() -> [LibrarySection] {
        let tree = FolderTree(shelf.folders)
        let candidates = books
        let current = filter.groupID
        let targets: [Grouping]
        let directTitle: String
        if filter == .starred {
            return candidates.isEmpty ? [] : [LibrarySection(id:UUID(),folder:nil,title:tr("星标文档","Starred"),path:"",books:candidates)]
        } else if let current {
            let children = shelf.folders.filter { $0.parent == current }
            if children.isEmpty {
                let folder = shelf.folders.first { $0.id == current }
                return candidates.isEmpty ? [] : [LibrarySection(id:current,folder:folder,title:folder?.name ?? tr("文档","Documents"),path:tree.title(current),books:candidates)]
            }
            let folder = shelf.folders.first { $0.id == current }
            directTitle = folder.map { _ in tr("当前分组","Current group") } ?? tr("当前分组","Current group")
            targets = children
        } else {
            directTitle = ""
            targets = shelf.folders.filter { $0.parent == nil }
        }
        var remaining = candidates
        var result = [LibrarySection]()
        if let current, candidates.contains(where: { $0.groups.contains(current) }) {
            let folder = shelf.folders.first { $0.id == current }
            let direct = candidates.filter { $0.groups.contains(current) }
            let directIDs = Set(direct.map(\.id))
            remaining.removeAll { directIDs.contains($0.id) }
            result.append(LibrarySection(id:current,folder:folder,title:directTitle,path:tree.title(current),books:direct))
        }
        for folder in targets {
            let selected = remaining.filter { book in
                book.groups.contains { tree.includes($0,in:folder.id) }
            }
            guard !selected.isEmpty else { continue }
            let selectedIDs = Set(selected.map(\.id))
            remaining.removeAll { selectedIDs.contains($0.id) }
            result.append(LibrarySection(id:folder.id,folder:folder,title:folder.name,path:tree.title(folder.id),books:selected))
        }
        if !remaining.isEmpty {
            result.append(LibrarySection(id:UUID(),folder:nil,title:tr("未分类","Uncategorized"),path:"",books:remaining))
        }
        return result
    }
}

struct LibrarySectionHeader: View {
    @ObservedObject var reader: Reader
    let section: LibrarySection
    let collapsed: Bool
    let toggle: () -> Void
    var body: some View {
        HStack(spacing:10) {
            Image(systemName:section.folder == nil ? "tray.full" : "folder.fill")
                .font(.system(size:14,weight:.medium)).foregroundStyle(Color.pine)
                .frame(width:27,height:27).background(Color(0xE3F0EA),in:RoundedRectangle(cornerRadius:7))
            VStack(alignment:.leading,spacing:2) {
                Text(section.title).font(.system(size:15,weight:.semibold))
                if !section.path.isEmpty && section.path != section.title {
                    Text(section.path).font(.system(size:11.5)).foregroundStyle(Color.muted).lineLimit(1)
                }
            }
            Text("\(section.books.count)").font(.system(size:12)).foregroundStyle(Color.muted).monospacedDigit()
            Spacer()
            Button {
                toggle()
            } label: {
                Image(systemName:collapsed ? "chevron.right" : "chevron.down")
                    .font(.system(size:11,weight:.semibold)).foregroundStyle(Color.muted)
                    .frame(width:25,height:25)
            }.buttonStyle(.plain).help(collapsed ? tr("展开分组","Expand group") : tr("折叠分组","Collapse group"))
        }
        .padding(.horizontal,12).frame(minHeight:46)
        .background(Color(0xF4F7F4),in:RoundedRectangle(cornerRadius:10))
        .contentShape(Rectangle())
        .onTapGesture {
            if let folder=section.folder { reader.filter = .group(folder.id); reader.query = "" }
        }
    }
}

struct LibraryHome: View {
    @ObservedObject var r: Reader
    @AppStorage("shelfGrid") var grid = true
    @FocusState var focused: Bool
    @State private var lastCover: Book?
    var title: String {
        switch r.filter {
        case .all: return tr("全部文档")
        case .starred: return tr("星标文档")
        case .group(let id): return FolderTree(r.shelf.folders).title(id)
        }
    }
    var header: some View {
        HStack(spacing:14) {
            Text(title).font(.system(size:24,weight:.semibold)).lineLimit(1).truncationMode(.middle).help(title)
            Text("\(r.books.count)").font(.system(size:14,weight:.medium)).foregroundStyle(Color.muted)
            Spacer()
            HStack(spacing:6) {
                Image(systemName:"magnifyingglass")
                TextField(tr("搜索文库"),text:$r.query).focused($focused).textFieldStyle(.plain)
                    .onExitCommand { r.query = ""; focused = false }
                if r.query.isEmpty { Text("⌘K").font(.caption) }
                else { Button { r.query = "" } label:{ Image(systemName:"xmark.circle.fill") }.buttonStyle(.plain) }
            }.foregroundStyle(Color.muted).padding(.horizontal,11).frame(width:206,height:34).background(Color(0xF1F3F1),in:RoundedRectangle(cornerRadius:9))
            .onChange(of:r.focusLibrary) { _,_ in focused = true }
            Glyph("folder.badge.plus",tr("导入文件夹  ⇧⌘O","Import folder  ⇧⌘O"),size:17) { r.pickFiles(foldersOnly:true) }
            Button { r.pickFiles() } label: {
                HStack(spacing:7) {
                    if r.importing>0 { ProgressView().controlSize(.small) } else { Image(systemName:"plus") }
                    Text(r.importing>0 ? tr("正在导入") : tr("导入 PDF")).fontWeight(.medium)
                }.padding(.horizontal,15).frame(height:34).foregroundStyle(.white).background(Color.pine,in:RoundedRectangle(cornerRadius:9))
            }.buttonStyle(.plain).help(tr("导入 PDF  ⌘O"))
        }
    }
    var body: some View {
        let tree = FolderTree(r.shelf.folders)
        let sections = r.librarySections()
        HStack(spacing:0) {
            LibraryPane(r:r)
            LibraryResizeHandle(reader:r)
            VStack(spacing:0) {
                header.padding(.horizontal,33).padding(.top,32).padding(.bottom,24)
                if let report = r.importSummary {
                    ImportReportView(report:report) { r.importSummary = nil }
                        .id(report.id).padding(.horizontal,33).padding(.bottom,16)
                }
                ScrollView {
                    VStack(spacing:0) {
                        if let b = (r.home ? r.active : lastCover), r.filter == .all && r.query.clean.isEmpty { ResumeCard(r:r,book:b).padding(.bottom,25) }
                        HStack(spacing:6) {
                            Menu {
                                Button(tr("按导入顺序")) { r.sortByName = false }
                                Button(tr("按名称排序")) { r.sortByName = true }
                            } label: { Text(r.sortByName ? tr("按名称") : tr("最近导入")).font(.system(size:14,weight:.semibold)) }
                                .menuStyle(.borderlessButton).fixedSize()
                            Spacer()
                            Glyph("square.grid.2x2",tr("网格视图"),active:grid,size:14) { grid = true }
                            Glyph("list.bullet",tr("列表视图"),active:!grid,size:15) { grid = false }
                            Menu {
                                Button(tr("新建分组…")) { r.form = .group(nil) }
                                if r.shelf.books.contains(where:{$0.sample}) {
                                    Divider()
                                    Button(tr("移除示例文档…")) { r.removal = .samples }
                                }
                            } label: { Image(systemName:"ellipsis").frame(width:26,height:24) }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        }.padding(.bottom,14)
                        if r.books.isEmpty {
                            VStack(spacing:15) {
                                Image(systemName:"books.vertical").font(.system(size:32,weight:.light)).foregroundStyle(Color.pine)
                                Text(!r.query.isEmpty ? tr("没有匹配的文档") : r.filter == .starred ? tr("右键点击文档即可加星标") : tr("拖入 PDF 或文件夹，按原目录整理","Drop PDFs or folders here to keep their structure")).foregroundStyle(Color.muted)
                            }.padding(.vertical,80)
                        } else {
                            ForEach(sections) { section in
                                LibrarySectionContent(reader:r,section:section,grid:grid,tree:tree)
                            }
                        }
                    }.padding(.horizontal,33).padding(.bottom,36)
                }
            }
        }.background(Color.white)
        .onChange(of:r.activeID,initial:true) { _,_ in if r.home { lastCover = r.active } }
    }
}


struct LibrarySectionContent: View {
    @ObservedObject var reader: Reader
    let section: LibrarySection
    let grid: Bool
    let tree: FolderTree
    @State private var collapsed = false
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:0) {
                LibrarySectionHeader(reader:reader,section:section,collapsed:collapsed,toggle:{collapsed.toggle()})
            }
            if !collapsed {
                if grid {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:214),spacing:20)],alignment:.leading,spacing:25) {
                        ForEach(section.books) { book in ShelfItem(r:reader,book:book,grid:true,tree:tree) }
                    }
                } else {
                    LazyVStack(spacing:5) {
                        ForEach(section.books) { book in ShelfItem(r:reader,book:book,grid:false,tree:tree) }
                    }
                }
            }
        }
        .padding(.bottom,24)
    }
}

struct ImportReportView: View {
    let report: ImportSummary
    let close: () -> Void
    @State private var expanded = false
    var body: some View {
        HStack(spacing:10) {
            Image(systemName:report.failures.isEmpty ? "checkmark.circle" : "exclamationmark.circle")
            VStack(alignment:.leading,spacing:4) {
                Text(report.description)
                if !report.failures.isEmpty {
                    DisclosureGroup(tr("\(report.failures.count) 项未导入","\(report.failures.count) skipped"),isExpanded:$expanded) {
                        ScrollView {
                            Text(report.failures.joined(separator:"\n")).textSelection(.enabled)
                                .frame(maxWidth:.infinity,alignment:.leading).foregroundStyle(Color.muted)
                        }.frame(maxHeight:92)
                    }
                }
            }
            Spacer()
            Glyph("xmark",tr("关闭","Dismiss"),size:12,close)
        }
        .font(.system(size:13)).foregroundStyle(Color.pine)
        .padding(.leading,15).padding(.trailing,8).padding(.vertical,7)
        .background(Color(0xEEF6F1),in:RoundedRectangle(cornerRadius:11))
    }
}
