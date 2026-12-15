import AppKit
import PDFKit

/// PDFKit's own removal acts on a single PDF annotation and bypasses the library.
/// Only replace the menu for a highlight created in this library.
final class ReadingPDFView: PDFView {
    weak var reader: Reader?

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let reader, let mark = reader.mark(at:event), !mark.isPageNote else {
            return super.menu(for:event)
        }
        let menu = NSMenu()
        let id = mark.id
        func command(_ title:String, _ icon:String, _ action:@escaping (Reader,Mark)->Void) -> NSMenuItem {
            let item = CommandItem(title,"",[]) { [weak reader] in
                guard let reader, let current = reader.active?.marks.first(where:{$0.id==id}) else { return }
                action(reader,current)
            }
            item.image = NSImage(systemSymbolName:icon,accessibilityDescription:nil)
            return item
        }
        let remove = command(mark.removalLabel + (mark.text.isEmpty ? "" : "…"),"eraser") { r,m in
            r.clearSelection()
            if m.text.isEmpty { r.remove(.mark(m)) }
            else { r.removal = .mark(m) }
        }
        remove.identifier = NSUserInterfaceItemIdentifier("removeHighlight")
        menu.addItem(remove)
        menu.addItem(command(mark.text.isEmpty ? tr("添加批注…") : tr("编辑批注…"),"square.and.pencil") { r,m in r.edit(m) })
        let colors = NSMenu()
        for tint in Tint.allCases {
            let item = command(tint.label,"circle.fill") { r,m in
                var updated = m
                updated.tint = tint
                r.commit(updated)
            }
            item.state = tint == mark.tint ? .on : .off
            item.image = item.image?.withSymbolConfiguration(.init(paletteColors:[tint.marker.withAlphaComponent(1)]))
            colors.addItem(item)
        }
        let change = NSMenuItem(title:tr("更改高亮颜色"),action:nil,keyEquivalent:"")
        change.image = NSImage(systemSymbolName:"highlighter",accessibilityDescription:nil)
        change.submenu = colors
        menu.addItem(change)
        if !mark.quote.isEmpty {
            menu.addItem(.separator())
            menu.addItem(command(tr("拷贝摘录"),"doc.on.doc") { _,m in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(m.quote,forType:.string)
            })
        }
        return menu
    }
}
