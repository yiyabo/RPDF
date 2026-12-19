import Foundation

// Store only direct membership. A parent's count is the union of its descendants.
struct FolderTree {
    struct Row: Identifiable {
        let folder: Grouping
        let depth: Int
        let hasChildren: Bool
        var id: UUID { folder.id }
    }
    private(set) var rows: [Row] = []
    private(set) var paths: [UUID:[UUID]] = [:]
    private var names: [UUID:String] = [:]

    init(_ groups:[Grouping], collapsed:Set<UUID> = []) {
        let children = Dictionary(grouping:groups,by:\.parent)
        var stack = (children[nil] ?? []).reversed().map { ($0, [UUID](), true) }
        while let (folder,parents,show) = stack.popLast() {
            guard paths[folder.id] == nil else { continue }
            let path = parents + [folder.id]
            paths[folder.id] = path
            names[folder.id] = folder.name
            let nested = children[folder.id] ?? []
            if show { rows.append(Row(folder:folder,depth:parents.count,hasChildren:!nested.isEmpty)) }
            let expanded = show && !collapsed.contains(folder.id)
            for child in nested.reversed() { stack.append((child,path,expanded)) }
        }
    }
    func title(_ id:UUID) -> String {
        (paths[id] ?? []).compactMap { names[$0] }.joined(separator:" / ")
    }
    func includes(_ id:UUID, in parent:UUID) -> Bool {
        paths[id]?.contains(parent) == true
    }
    func counts(_ books:[Book]) -> [UUID:Int] {
        var result = [UUID:Int]()
        for book in books {
            let ids = Set(book.groups.flatMap { paths[$0] ?? [] })
            for id in ids { result[id,default:0] += 1 }
        }
        return result
    }
}

extension Shelf {
    mutating func removeGroup(_ group:Grouping) {
        folders.removeAll { $0.id == group.id }
        for i in folders.indices where folders[i].parent == group.id {
            let name = folders[i].name
            var candidate = name
            var suffix = 2
            while folders.contains(where:{ $0.parent == group.parent && $0.name == candidate }) {
                candidate = "\(name) (\(suffix))"
                suffix += 1
            }
            folders[i].name = candidate
            folders[i].parent = group.parent
        }
        for i in books.indices { books[i].groups.remove(group.id) }
    }
}

struct ImportSummary: Identifiable {
    let id = UUID()
    let added: Int
    let duplicates: Int
    let created: Int
    let failures: [String]
    var description: String {
        if added + duplicates == 0 && failures.isEmpty {
            return tr("文件夹中没有 PDF","No PDFs in this folder")
        }
        let english = "\(added) new PDF\(added == 1 ? "" : "s") · \(duplicates) duplicate\(duplicates == 1 ? "" : "s") · \(created) new group\(created == 1 ? "" : "s")"
        return tr("新增 \(added) 篇  ·  重复 \(duplicates) 次  ·  新建 \(created) 个分组",english)
    }
}

struct FolderImport {
    struct Entry {
        let id: UUID
        let path: [String]
    }
    private(set) var entries = [Entry]()
    private(set) var additions = [Book]()
    private(set) var failures = [String]()
    private(set) var hasFolder = false
    private let storage: Storage
    private var bySize = [Int:[UUID]]()
    private let keys: Set<URLResourceKey> = [
        .isDirectoryKey,.isPackageKey,.isSymbolicLinkKey,.isRegularFileKey,.isAliasFileKey,.fileSizeKey
    ]

    init(storage:Storage, existing:[Book], urls:[URL]) {
        self.storage = storage
        // Sample books have their own lifecycle ("Remove samples").
        for book in existing where !book.sample {
            let size = book.bytes ?? (try? storage.url(book.id).resourceValues(forKeys:[.fileSizeKey]).fileSize)
            if let size { bySize[size,default:[]].append(book.id) }
        }
        for url in urls { scan(url) }
    }
    private mutating func scan(_ root:URL) {
        let access = root.startAccessingSecurityScopedResource()
        defer { if access { root.stopAccessingSecurityScopedResource() } }
        guard root.isFileURL else { failures.append(root.lastPathComponent); return }
        let own = storage.folder.resolvingSymlinksInPath().standardizedFileURL.path
        var pending: [(URL,[String])] = [(root,[])]
        while let (url,parents) = pending.popLast() {
            let name = url.lastPathComponent
            let path = parents + [name]
            do {
                let info = try url.resourceValues(forKeys:keys)
                if info.isSymbolicLink == true || info.isAliasFile == true { continue }
                if info.isDirectory == true {
                    hasFolder = true
                    let physical = url.resolvingSymlinksInPath().standardizedFileURL.path
                    guard !name.isEmpty, name != "/", name != "__MACOSX", info.isPackage != true,
                          physical != own, !physical.hasPrefix(own + "/") else { continue }
                    let files = try storage.fm.contentsOfDirectory(at:url,includingPropertiesForKeys:Array(keys),options:.skipsHiddenFiles)
                    for file in files.sorted(by:{ $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedDescending }) {
                        pending.append((file,path))
                    }
                } else if info.isRegularFile == true && url.pathExtension.lowercased() == "pdf" {
                    try autoreleasepool { try add(url,size:info.fileSize,parents:parents) }
                } else if parents.isEmpty { failures.append(name) }
            } catch {
                failures.append(path.joined(separator:" / ") + " · " + error.localizedDescription)
            }
        }
    }
    private mutating func add(_ url:URL,size:Int?,parents:[String]) throws {
        // Compare only same-size candidates, including earlier copies in this batch.
        if let size, let id = bySize[size]?.first(where:{
            storage.fm.contentsEqual(atPath:storage.url($0).path,andPath:url.path)
        }) {
            entries.append(Entry(id:id,path:parents))
            return
        }
        let book = try storage.copyIn(url)
        additions.append(book)
        if let size { bySize[size,default:[]].append(book.id) }
        entries.append(Entry(id:book.id,path:parents))
    }
    func discardCopies() {
        for book in additions { try? storage.fm.removeItem(at:storage.url(book.id)) }
    }

    // Resolve names against siblings at commit time, never capture a stale shelf.
    func apply(to shelf:inout Shelf,destination:UUID?,star:Bool) -> (ImportSummary,Filter) {
        struct Key: Hashable { let parent:UUID?; let name:String }
        var folders = [Key:Grouping]()
        for g in shelf.folders { folders[Key(parent:g.parent,name:g.name)] = g }
        let originalCount = shelf.folders.count
        let direct = shelf.folders.first { $0.id == destination }?.id
        shelf.books.insert(contentsOf:additions,at:0)
        var indexes = [UUID:Int]()
        for i in shelf.books.indices { indexes[shelf.books[i].id] = i }
        var roots = Set<UUID>()
        var errors = failures
        for entry in entries {
            guard let i = indexes[entry.id] else {
                errors.append(tr("导入期间文档已从文库移除。","Document removed during import."))
                continue
            }
            var parent: Grouping?
            for name in entry.path {
                let key = Key(parent:parent?.id,name:name)
                if let existing = folders[key] { parent = existing }
                else {
                    let color = parent?.color ?? (shelf.folders.count % Grouping.colors.count)
                    let group = Grouping(name:name,color:color,parent:parent?.id)
                    shelf.folders.append(group)
                    folders[key] = group
                    parent = group
                }
                if let group = parent, group.parent == nil { roots.insert(group.id) }
            }
            if let id = parent?.id ?? direct { shelf.books[i].groups.insert(id) }
            if entry.path.isEmpty && star { shelf.books[i].star = true }
        }
        let report = ImportSummary(added:additions.count,duplicates:entries.count-additions.count,
                                   created:shelf.folders.count-originalCount,failures:errors)
        if hasFolder {
            if roots.count == 1, let id = roots.first, !entries.contains(where:{$0.path.isEmpty}) {
                return (report,.group(id))
            }
            return (report,.all)
        }
        return (report,direct.map(Filter.group) ?? (star ? .starred : .all))
    }
}
