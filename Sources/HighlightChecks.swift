#if CHECK
import AppKit
import PDFKit

@MainActor
func checkHighlights(_ app:AppDelegate, _ folder:URL) async {
    let r = app.reader!, window = app.window!
    var errors = 0
    func check(_ value:Bool, _ name:String) {
        if !value { errors += 1 }
        print(value ? "PASS" : "FAIL", name)
        fflush(stdout)
    }
    func settle(_ delay:UInt64 = 220) async { try? await Task.sleep(nanoseconds:delay*1_000_000) }
    func event(_ line:LineBox) -> NSEvent? {
        guard let page = r.pdf?.page(at:line.page) else { return nil }
        let xy = NSPoint(x:line.rect.midX,y:line.rect.midY)
        let local = r.view.convert(xy,from:page)
        guard r.view.bounds.contains(local) else { return nil }
        return NSEvent.mouseEvent(with:.rightMouseDown,location:r.view.convert(local,to:nil),
            modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,
            context:nil,eventNumber:1,clickCount:1,pressure:1)
    }
    func menu(_ line:LineBox) -> NSMenu? {
        guard let e = event(line), let hit = window.contentView?.hitTest(e.locationInWindow),
              hit === r.view || hit.isDescendant(of:r.view) else { return nil }
        return hit.menu(for:e)
    }
    func removeFromMenu(_ line:LineBox) -> Bool {
        guard let m = menu(line), let i = m.items.firstIndex(where:{$0.identifier?.rawValue=="removeHighlight"}) else { return false }
        print("menu",m.items[i].title)
        m.performActionForItem(at:i)
        return true
    }
    defer {
        try? String(errors).write(to:folder.appendingPathComponent("failures"),atomically:true,encoding:.utf8)
        print("Highlight failures",errors)
        NSApp.terminate(nil)
    }
    guard let id = r.shelf.books.first(where:{$0.sample && $0.pages==3})?.id else { check(false,"fixture");return }
    r.resume(id)
    await settle(640)
    r.go(0)
    guard let doc = r.pdf, let first = doc.page(at:0),
          let span = doc.selection(from:first,at:.init(x:222,y:418),to:first,at:.init(x:218,y:371)),
          let nearby = doc.findString("半山有一座只剩下石基的亭子",withOptions:[]).first,
          let other = Mark.make(nearby,in:doc,tint:.jade) else { check(false,"sample selection");return }
    let initial = r.marks.count
    r.commit(other)
    r.view.currentSelection = span
    r.highlight(.jade)
    guard let mark = r.active?.marks.last, mark.lines.count==3 else { check(false,"single drag makes one three-line mark");return }
    check(r.marks.count==initial+2,"two separate same-color actions")
    let ann = r.items[mark.id]?.first
    check(r.items[mark.id]?.count==1 && ann?.quadrilateralPoints?.count==12,"one PDF annotation with three quads")
    check(mark.lines.allSatisfy { first.annotation(at:NSPoint(x:$0.rect.midX,y:$0.rect.midY)) === ann },"all lines hit the same highlight")
    check(first.annotation(at:NSPoint(x:384,y:372)) !== ann,"end-of-line whitespace excluded")
    if let data = doc.dataRepresentation(), let exported = PDFDocument(data:data), let page = exported.page(at:0) {
        let mid = mark.lines[1].rect
        check(page.annotation(at:NSPoint(x:mid.midX,y:mid.midY))?.quadrilateralPoints?.count==12,"export keeps one multiline highlight")
        try? data.write(to:folder.appendingPathComponent("grouped.pdf"))
    } else { check(false,"export") }
    r.open(id)
    await settle()
    guard let reopened = r.pdf?.page(at:0) else { check(false,"reopen");return }
    check(r.items[mark.id]?.count==1 && mark.lines.allSatisfy { line in
        guard let e = event(line) else { return false }
        return r.mark(at:e)?.id == mark.id
    },"existing library groups resolve from every line")
    snap(app,folder,"marked")
    check(removeFromMenu(mark.lines[1]),"right-click middle line invokes remove for whole action")
    await settle()
    snap(app,folder,"removed")
    check(r.items[mark.id]==nil && !r.marks.contains(where:{$0.id==mark.id}),"removed from annotation list")
    check(mark.lines.allSatisfy{ reopened.annotation(at:NSPoint(x:$0.rect.midX,y:$0.rect.midY))==nil },"all three original lines clear")
    check(r.items[other.id]?.first?.page === reopened && r.marks.count==initial+1,"adjacent same-color mark remains")
    r.open(id)
    await settle()
    check(!r.marks.contains(where:{$0.id==mark.id}) && r.items[other.id]?.count==1,"deletion survives reopening")
    guard let current = r.pdf, let a = current.page(at:0), let b = current.page(at:1),
          let across = current.selection(from:a,at:.init(x:370,y:141),to:b,at:.init(x:240,y:571)),
          let cross = Mark.make(across,in:current,tint:.rose),
          let line = cross.lines.first(where:{$0.page==1 && $0.rect.midY<775}) else {
        check(false,"multi-page selection");return
    }
    r.commit(cross)
    let attached = r.items[cross.id] ?? []
    check(attached.count==2 && Set(cross.lines.map(\.page)).count==2,"one logical mark across two PDF pages")
    r.go(1)
    await settle()
    check(removeFromMenu(line),"remove from second page")
    check(attached.allSatisfy{$0.page==nil} && r.items[cross.id]==nil && r.marks.count==initial+1,"both pages clear without affecting other marks")
    var commented = mark
    commented.text = "Test comment"
    r.commit(commented)
    r.go(0)
    await settle()
    check(removeFromMenu(commented.lines[2]),"remove from last line of a commented highlight")
    if case .mark(let requested) = r.removal {
        check(requested.id==commented.id && r.items[requested.id] != nil,"comment deletion requires confirmation")
        r.removal = nil
        r.remove(.mark(requested))
    } else { check(false,"comment confirmation") }
    r.remove(.mark(other))
    let saved = try? r.storage.load()
    check(saved?.books.first(where:{$0.id==id})?.marks.count==initial,"library restored with untouched originals")
}
#endif
