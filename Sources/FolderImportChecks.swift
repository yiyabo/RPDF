#if CHECK
import AppKit
import PDFKit

@MainActor func checkFolderImport(_ app:AppDelegate,_ tmp:URL,restore:Bool) async {
    let reader = app.reader!
    let fm = FileManager.default
    let fixture = fm.temporaryDirectory.appendingPathComponent("RPDF-folder-test-"+UUID().uuidString)
    let root = fixture.appendingPathComponent("论文集")
    var failures = 0
    func check(_ pass:Bool,_ message:String) {
        print(pass ? "PASS":"FAIL",message)
        fflush(stdout)
        if !pass { failures += 1 }
    }
    func waitForImport() async {
        for _ in 0..<300 {
            if reader.importing == 0 { return }
            try? await Task.sleep(nanoseconds:40_000_000)
        }
        check(false,"import timed out")
    }
    func snapshot(_ label:String) async {
        guard ProcessInfo.processInfo.environment["PAPER_SNAP"] == "1" else { return }
        try? await Task.sleep(nanoseconds:550_000_000)
        guard let view=app.window.contentView, let image=view.bitmapImageRepForCachingDisplay(in:view.bounds) else {return}
        view.cacheDisplay(in:view.bounds,to:image)
        try? image.representation(using:.png,properties:[:])?.write(to:tmp.appendingPathComponent(label+".png"))
    }
    defer {
        try? fm.removeItem(at:fixture)
        try? String(failures).write(to:tmp.appendingPathComponent("failures"),atomically:true,encoding:.utf8)
        NSApp.terminate(nil)
    }
    do {
        if restore {
            let tree = FolderTree(reader.shelf.folders)
            let shared = reader.shelf.books.first { $0.title == "Shared paper" }
            check(shared?.groups.count == 2 && shared?.star == true && shared?.marks.first?.text == "Keep", "restart retains both paths, stars and notes")
            let titles = Set(shared?.groups.map(tree.title) ?? [])
            check(titles == ["论文集 / 机器学习 / 综述","论文集 / 统计学 / 综述"], "distinct same-name branches survive restart")
            if let parent=reader.shelf.folders.first(where:{$0.name=="论文集"}) {
                reader.filter = .group(parent.id)
                check(reader.books.count == 3, "parent filter restored")
                await snapshot("restored")
                reader.remove(.group(parent))
                check(reader.shelf.folders.filter{$0.parent == nil}.count == 4 && reader.shelf.books.count == 6,"remove parent keeps branches and papers")
            } else { check(false,"missing parent") }
            return
        }
        let originalID = reader.activeID
        let originalBooks = reader.shelf.books.count
        let originalGroups = reader.shelf.folders.count
        let source = Bundle.main.url(forResource:"Shore",withExtension:"pdf")!
        let before = try Data(contentsOf:source)
        for dir in ["机器学习/综述","统计学/综述","空目录",".private"] {
            try fm.createDirectory(at:root.appendingPathComponent(dir),withIntermediateDirectories:true)
        }
        for (name,file) in [("导读.pdf","Hills"),("机器学习/综述/方法.PDF","Shore"),("统计学/综述/另一份.pdf","Shore"),("统计学/海岸.pdf","Sea"),(".private/private.pdf","Space")] {
            try fm.copyItem(at:Bundle.main.url(forResource:file,withExtension:"pdf")!,to:root.appendingPathComponent(name))
        }
        try Data("skip".utf8).write(to:root.appendingPathComponent("空目录/README.txt"))
        try Data("broken".utf8).write(to:root.appendingPathComponent("bad.pdf"))
        try fm.createSymbolicLink(at:root.appendingPathComponent("loop"),withDestinationURL:root)
        // Exercise the same delegate entry used by Finder with the app open.
        app.application(NSApp,open:[root])
        await waitForImport()
        check(reader.home && reader.activeID == originalID, "folder import remains in library")
        guard let summary=reader.importSummary, let parent=reader.shelf.folders.first(where:{$0.name=="论文集"}),
              let book=reader.shelf.books.first(where:{$0.groups.count == 2}) else {
            check(false,"missing import result");return
        }
        check(summary.added == 3 && summary.duplicates == 1 && summary.created == 5 && summary.failures.count == 1, "only PDF branches, uppercase extension, broken file reported")
        check(reader.books.count == 3 && reader.shelf.books.count == originalBooks+3, "distinct count across nested folders")
        let tree = FolderTree(reader.shelf.folders)
        check(tree.counts(reader.shelf.books)[parent.id] == 3 && reader.shelf.folders.count == originalGroups+5, "root and child counts")
        check(FolderTree(reader.shelf.folders,collapsed:[parent.id]).rows.count == originalGroups+1,"collapse retains tree")
        await snapshot("imported")
        reader.filter = .group(book.groups.first!)
        check(reader.books.map(\.id) == [book.id],"leaf filter")
        reader.update(book.id) { b in
            b.title = "Shared paper"
            b.star = true
            b.marks = [Mark(page:0,text:"Keep",tint:.jade)]
        }
        reader.accept([root])
        reader.accept([root])
        await waitForImport()
        check(reader.importSummary?.added == 0 && reader.importSummary?.duplicates == 4 && reader.importSummary?.created == 0,"queued repeat import reuses groups and papers")
        let saved = try reader.storage.load()
        check(saved.books.first(where:{$0.id==book.id})?.marks.first?.text == "Keep","repeat import preserves existing metadata")
        check((try Data(contentsOf:root.appendingPathComponent("机器学习/综述/方法.PDF"))) == before,"source PDF unchanged")
        reader.accept([root.appendingPathComponent("空目录")])
        await waitForImport()
        check(reader.importSummary?.added == 0 && reader.shelf.folders.count == originalGroups+5, "no empty groups")
        check(!fm.fileExists(atPath:reader.assistant.file.path),"no AI setup needed")
        let other = fixture.appendingPathComponent("另一组")
        try fm.createDirectory(at:other,withIntermediateDirectories:true)
        let single = other.appendingPathComponent("方法.PDF")
        try fm.copyItem(at:Bundle.main.url(forResource:"Space",withExtension:"pdf")!,to:single)
        reader.accept([single],to:parent.id)
        await waitForImport()
        check(!reader.home && reader.active?.groups.contains(parent.id) == true && reader.active?.pages == 2,"ordinary PDF still opens and joins selected group")
        let sameName = reader.shelf.books.filter { $0.title == "方法" }
        let count = reader.shelf.books.count
        reader.accept([single])
        await waitForImport()
        check(reader.shelf.books.count == count && sameName.count == 1,"repeat standalone PDF has no extra copy")
        if let imported = reader.active {
            reader.showHome()
            reader.remove(.book(imported))
        }
        check(fm.fileExists(atPath:single.path),"removing a copy leaves the user's file untouched")
    } catch { check(false,error.localizedDescription) }
}
#endif
