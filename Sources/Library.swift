import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

extension NSColor {
    convenience init(rgb: Int) {
        self.init(srgbRed: CGFloat(rgb >> 16 & 255)/255, green: CGFloat(rgb >> 8 & 255)/255,
                  blue: CGFloat(rgb & 255)/255, alpha: 1)
    }
}
extension Color {
    init(_ rgb: Int) { self.init(nsColor: NSColor(rgb: rgb)) }
    static let pine = Color(0x286E60)
    static let ink = Color(0x232E2E)
    static let muted = Color(0x717978)
    static let fog = Color(0xE9EFEB)
    static let divider = Color(0xDFE3E1)
}
enum Tint: Int, CaseIterable, Codable {
    case honey, jade, sky, rose, lilac
    var label: String { [tr("杏黄"),tr("薄荷"),tr("晴蓝"),tr("珊瑚"),tr("丁香")][rawValue] }
    var dot: Color { Color([0xF3CA54,0x79C8A4,0x83B8ED,0xF19C92,0xB4A0E2][rawValue]) }
    var marker: NSColor { NSColor(rgb: [0xFFE279,0x92E2BA,0xA2D1FF,0xFFAFA9,0xCFB8FF][rawValue]).withAlphaComponent(0.68) }
}
struct LineBox: Codable {
    let page: Int
    let rect: CGRect
}
struct Mark: Codable, Identifiable {
    var id = UUID()
    var page: Int
    var text = ""
    var quote = ""
    var lines: [LineBox] = []
    var tint: Tint
    var isPageNote: Bool { lines.isEmpty }
    var removalLabel: String {
        if isPageNote { return tr("删除批注") }
        return lines.count > 1 ? tr("移除本次高亮（共 \(lines.count) 行）","Remove highlight (\(lines.count) lines)") : tr("移除高亮")
    }
    static func make(_ selection: PDFSelection, in doc: PDFDocument, tint: Tint) -> Mark? {
        var boxes: [LineBox] = []
        for line in selection.selectionsByLine() {
            for page in line.pages where page.document === doc {
                let rect = line.bounds(for: page).intersection(page.bounds(for: .cropBox))
                if !rect.isEmpty && rect.width.isFinite && rect.height.isFinite {
                    boxes.append(LineBox(page: doc.index(for: page), rect: rect))
                }
            }
        }
        guard let page = boxes.first?.page else { return nil }
        let quote = selection.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return Mark(page: page, quote: quote, lines: boxes, tint: tint)
    }
    @discardableResult func attach(to doc: PDFDocument) -> [PDFAnnotation] {
        var attached = [PDFAnnotation]()
        func add(_ page: PDFPage, _ box: CGRect, _ kind: PDFAnnotationSubtype, _ rects:[CGRect] = []) {
            let a = PDFAnnotation(bounds: box, forType: kind, withProperties: nil)
            if kind == .highlight {
                // One native annotation per page. QuadPoints use annotation-local
                // coordinates in PDFKit, ordered top left, top right, bottom left, bottom right.
                a.quadrilateralPoints = rects.flatMap { line -> [NSValue] in
                    let r = line.offsetBy(dx:-box.minX,dy:-box.minY)
                    return [NSPoint(x:r.minX,y:r.maxY),NSPoint(x:r.maxX,y:r.maxY),
                            NSPoint(x:r.minX,y:r.minY),NSPoint(x:r.maxX,y:r.minY)].map { NSValue(point:$0) }
                }
            }
            a.color = tint.marker
            a.userName = applicationName
            if !text.isEmpty && attached.isEmpty { a.contents = text }
            if kind == .text { a.iconType = .comment }
            page.addAnnotation(a)
            attached.append(a)
        }
        if isPageNote, let p = doc.page(at: page) {
            let b = p.bounds(for: .cropBox)
            let index = p.annotations.filter { $0.type == "Text" }.count
            let row = CGFloat(index % max(1, Int(b.height/26)-1))
            add(p, CGRect(x:b.maxX-30,y:b.maxY-35-26*row,width:20,height:20),.text)
        } else {
            let groups = Dictionary(grouping:lines,by:\.page)
            for index in groups.keys.sorted() {
                guard let p = doc.page(at:index), let rects = groups[index]?.map(\.rect) else { continue }
                add(p,rects.reduce(CGRect.null) { $0.union($1) },.highlight,rects)
            }
        }
        return attached
    }
}
struct Grouping: Codable, Identifiable {
    var id = UUID()
    var name: String
    var color: Int
    var parent: UUID? = nil
    static let colors = [0x688AC1,0xCF925F,0x5E9D88,0xA385BE,0xD47C85,0x7797A7]
    var shade: Color { Color(Self.colors[color % Self.colors.count]) }
}
struct Book: Codable, Identifiable {
    var id = UUID()
    var title: String
    var pages: Int
    var groups: Set<UUID> = []
    var sample = false
    var star = false
    var page = 0
    var offset: Double?
    var zoom: CGFloat?
    var fitWidth: Bool?
    var marks: [Mark] = []
    var origin: String?
    var visited = Date()
    var bytes: Int?
}
struct Shelf: Codable {
    var books: [Book] = []
    var folders: [Grouping] = []
    var current: UUID?
    var left = true
    var right = true
}
enum Filter: Equatable {
    case all, starred, group(UUID)
    var groupID: UUID? { if case .group(let id) = self { return id }; return nil }
    func accepts(_ book: Book,tree:FolderTree) -> Bool {
        switch self {
        case .all: return true
        case .starred: return book.star
        case .group(let id): return book.groups.contains { tree.includes($0,in:id) }
        }
    }
}
enum Form: Identifiable {
    case group(Grouping?,assign: UUID? = nil), note(Mark), rename(Book)
    var id: String {
        switch self {
        case .group: return "group"
        case .note(let m): return m.id.uuidString
        case .rename(let b): return b.id.uuidString
        }
    }
}
struct Notice: Identifiable {
    var id = UUID()
    var message: String
}
enum Removal: Identifiable {
    case book(Book), group(Grouping), mark(Mark), samples
    var id: String { title }
    var title: String {
        switch self {
        case .book(let b): return tr("移除《\(b.title)》？","Remove “\(b.title)”?")
        case .group(let g): return tr("删除分组“\(g.name)”？","Delete group “\(g.name)”?")
        case .mark(let m): return m.removalLabel + tr("？","?")
        case .samples: return tr("移除所有示例文档？")
        }
    }
    var detail: String {
        switch self {
        case .book,.samples: return tr("将移除文库中的副本和对应标注。原始 PDF 不受影响。")
        case .group: return tr("子分组会上移一级，文档和标注都会保留。","Subgroups move up one level. Documents and annotations are kept.")
        case .mark(let m):
            if m.isPageNote { return tr("将删除这条页面批注。") }
            return m.text.isEmpty ? tr("只移除这一次划选的高亮，其他高亮会保留。") : tr("这次划选的高亮和附带的批注将一起移除。")
        }
    }
}
final class Storage {
    let folder: URL
    let fm = FileManager.default
    var index: URL { folder.appendingPathComponent("Library.json") }
    var docs: URL { folder.appendingPathComponent("Documents",isDirectory:true) }
    init(at root: URL? = nil) {
        folder = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ZhiJianReader",isDirectory:true)
    }
    func url(_ id: UUID) -> URL { docs.appendingPathComponent(id.uuidString + ".pdf") }
    func save(_ s: Shelf) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(s).write(to:index,options:.atomic)
    }
    func load() throws -> Shelf {
        try fm.createDirectory(at:docs,withIntermediateDirectories:true)
        if fm.fileExists(atPath:index.path) {
            return try JSONDecoder().decode(Shelf.self,from:Data(contentsOf:index))
        }
        var shelf = Shelf(folders:[Grouping(name:tr("论文"),color:0),Grouping(name:tr("随笔"),color:1)])
        for (file,name,group) in [("Hills",tr("山的另一种时间","Another Measure of Time"),1),("Space",tr("留白与阅读节奏","White Space and Reading"),0),("Sea",tr("潮汐来信","Letters from the Shore"),1)] {
            guard let u = Bundle.main.url(forResource:file,withExtension:"pdf"),
                  let doc = PDFDocument(url:u) else { continue }
            var b = Book(title:name,pages:doc.pageCount,groups:[shelf.folders[group].id],sample:true)
            try fm.copyItem(at:u,to:url(b.id))
            if file=="Hills" {
                for (phrase,comment,tint) in [
                    ("在山里，时间有两种走法。",tr("手表记下的是刻度，雾散开的速度却要等一等才能看见。","A watch counts the seconds. To see the mist lift, you have to wait."),Tint.honey),
                    ("岩层把一次次短暂的变化，叠成了山的年轮。","",Tint.jade),
                    ("水只带走了叶子，把那个漩涡留在原地。",tr("下次去溪边，试着追踪一片叶子。","Next time I visit the stream, I’ll follow a single leaf."),Tint.sky)] {
                    if let s = doc.findString(phrase,withOptions:[]).first, var m = Mark.make(s,in:doc,tint:tint) {
                        m.text = comment
                        b.marks.append(m)
                    }
                }
            }
            shelf.books.append(b)
        }
        shelf.current = shelf.books.first?.id
        try save(shelf)
        return shelf
    }
    func copyIn(_ file: URL) throws -> Book {
        let scope = file.startAccessingSecurityScopedResource()
        defer { if scope { file.stopAccessingSecurityScopedResource() } }
        guard file.isFileURL, let doc = PDFDocument(url:file), doc.isLocked || doc.pageCount > 0 else {
            throw NSError(domain:applicationName,code:1,userInfo:[NSLocalizedDescriptionKey:tr("无法读取此 PDF，文件可能已损坏。")])
        }
        var book = Book(title:file.deletingPathExtension().lastPathComponent,pages:doc.isLocked ? 0 : doc.pageCount)
        book.origin = file.standardizedFileURL.path
        book.bytes = try? file.resourceValues(forKeys:[.fileSizeKey]).fileSize
        let dest = url(book.id)
        let source = file.resolvingSymlinksInPath()
        try fm.copyItem(at:source,to:dest)
        return book
    }
}
