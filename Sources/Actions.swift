import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

extension Reader {
    func toggleFolder(_ folder: UUID, book id: UUID) {
        update(id) { b in
            if b.groups.contains(folder) { b.groups.remove(folder) } else { b.groups.insert(folder) }
        }
        save()
    }
    func toggleStar(_ id: UUID) {
        update(id) { $0.star.toggle() }
        save()
    }
    func storeGroup(_ group: Grouping?, name: String, color: Int, assign: UUID? = nil) {
        if let group, let i = shelf.folders.firstIndex(where:{$0.id==group.id}) {
            shelf.folders[i].name = name
            shelf.folders[i].color = color
        } else {
            let newGroup = Grouping(name:name,color:color)
            shelf.folders.append(newGroup)
            if let assign { update(assign) { $0.groups.insert(newGroup.id) } }
            filter = .group(newGroup.id)
            query = ""
            if assign == nil { showHome() }
        }
        form = nil
        save()
    }
    func remove(_ target: Removal) {
        let previous = shelf
        var obsolete: [UUID] = []
        switch target {
        case .mark(let m):
            guard active?.marks.contains(where: { $0.id == m.id }) == true else { return }
            update(activeID) { $0.marks.removeAll { $0.id==m.id } }
        case .group(let g):
            if filter.groupID == g.id { filter = .all }
            shelf.removeGroup(g)
            collapsedGroups.remove(g.id)
        case .book(let b): obsolete = [b.id]
        case .samples: obsolete = shelf.books.filter(\.sample).map(\.id)
        }
        shelf.books.removeAll { obsolete.contains($0.id) }
        let wasOpen = activeID.map { obsolete.contains($0) } ?? false
        if wasOpen { shelf.current = books.first?.id ?? shelf.books.first?.id }
        guard save() else { shelf = previous; return }
        if case .mark(let m) = target {
            detach(m.id)
            if focusedMark == m.id { focusedMark = nil }
            view.needsDisplay = true
            return
        }
        translation.forget(obsolete,storage:storage)
        assistant.forget(obsolete)
        if wasOpen {
            closeSearch()
            clearSelection()
            pdf?.delegate = nil; pdf = nil; view.document = nil
            items.removeAll()
            locked = false
            if let id = activeID { open(id,show:!home) } else { home = true }
        }
        for id in obsolete {
            do { try FileManager.default.removeItem(at:storage.url(id)) }
            catch { notice = Notice(message:tr("已移出文库，副本未能从磁盘移除。\n") + error.localizedDescription) }
        }
    }
    func pickFiles(foldersOnly:Bool = false) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = !foldersOnly
        panel.canChooseDirectories = true
        if !foldersOnly { panel.allowedContentTypes = [.pdf,.folder] }
        panel.allowsMultipleSelection = true
        panel.prompt = tr("导入")
        panel.message = tr("PDF 将拷贝到文库，文件夹层级会保留。原件保持不变。","RPDF copies PDFs into your library and keeps their folder structure. Originals stay in place.")
        if panel.runModal() == .OK { accept(panel.urls) }
    }
    func accept(_ urls: [URL], to folder: UUID? = nil) {
        guard ready, !urls.isEmpty else { return }
        let destination = folder ?? filter.groupID
        pendingImports.append((urls,destination,filter == .starred && destination == nil))
        if importing == 0 { importNext() }
    }
    private func importNext() {
        guard !pendingImports.isEmpty else { importing = 0; return }
        let (urls,destination,star) = pendingImports.removeFirst()
        importing = 1
        importSummary = nil
        let storage = self.storage
        let existing = shelf.books
        DispatchQueue.global(qos:.userInitiated).async {
            let batch = FolderImport(storage:storage,existing:existing,urls:urls)
            DispatchQueue.main.async { [weak self] in
                guard let self else { batch.discardCopies(); return }
                defer { self.importNext() }
                var updated = self.shelf
                let (report,scope) = batch.apply(to:&updated,destination:destination,star:star)
                if !batch.entries.isEmpty {
                    do { try storage.save(updated) }
                    catch {
                        batch.discardCopies()
                        self.notice = Notice(message:tr("文库未能保存。","Could not save the library. ")+error.localizedDescription)
                        return
                    }
                    self.shelf = updated
                    self.query = ""
                    self.filter = scope
                }
                if batch.hasFolder {
                    if !self.home { self.showHome() }
                    if let id = scope.groupID { self.collapsedGroups.remove(id) }
                    self.importSummary = report
                } else {
                    if let id = batch.entries.first?.id,self.form == nil { self.open(id) }
                    if !report.failures.isEmpty { self.notice = Notice(message:report.failures.joined(separator:"\n")) }
                }
            }
        }
    }
    func export() {
        guard let doc = pdf, !locked, let active else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = active.title + tr("（含标注）.pdf")
        panel.prompt = tr("导出")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard !shelf.books.contains(where:{ storage.url($0.id).standardizedFileURL == url.standardizedFileURL }),
              let data = doc.dataRepresentation() else { notice = Notice(message:tr("无法导出，请选择文库之外的位置并确认文件允许拷贝。")); return }
        do { try data.write(to:url,options:.atomic) }
        catch { notice = Notice(message:error.localizedDescription) }
    }
}
