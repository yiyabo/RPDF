import SwiftUI
import AppKit
import PDFKit

/// Store the selected text in page coordinates, independent of scrolling.
struct SelectionAnchor {
    let boxes: [(PDFPage, CGRect)]

    init?(_ selection:PDFSelection, in view:PDFView) {
        let visible = view.visiblePages
        let pages = selection.pages.filter { page in visible.contains { $0 === page } }
        boxes = pages.map { ($0,selection.bounds(for:$0)) }.filter { !$0.1.isEmpty }
        if boxes.isEmpty { return nil }
    }

    func rect(in view:PDFView) -> CGRect {
        let size = view.bounds.size
        var result = CGRect.null
        for (page,box) in boxes {
            var pos = view.convert(box,from:page)
            if !view.isFlipped { pos.origin.y = size.height-pos.maxY }
            result = result.union(pos)
        }
        // Once the passage passes the viewport edge, keep its controls reachable.
        let x = max(0,min(size.width-1,result.minX))
        let y = max(0,min(size.height-1,result.minY))
        return CGRect(x:x,y:y,width:max(1,min(size.width,result.maxX)-x),
                      height:max(1,min(size.height,result.maxY)-y)).integral
    }

    func palette(in view:PDFView) -> CGPoint {
        let r = rect(in:view)
        return CGPoint(x:r.midX,y:r.minY>=62 ? r.minY-32 : r.maxY+32)
    }
}

/// Coordinates are in the unchanged PDF viewport, measured from its top left.
struct TranslationLayout {
    let selected: CGRect
    let toolbar: CGRect
    let card: CGRect
    let viewport: CGSize

    static func place(source:CGRect, viewport:CGSize, characters:Int, measured:CGFloat? = nil) -> Self? {
        let bounds = CGRect(origin:.zero,size:viewport)
        let rect = source.intersection(bounds).integral
        guard !rect.isNull, !rect.isEmpty, viewport.width >= 332 else { return nil }
        let barAbove = rect.minY >= 62
        let barX = max(163,min(rect.midX,viewport.width-163))
        let bar = CGRect(x:barX-155,y:barAbove ? rect.minY-53 : rect.maxY+11,width:310,height:42)
        let width = min(viewport.width-24,542,max(410,rect.width+24))
        let x = min(max(12,rect.midX-width/2),viewport.width-12-width)
        let estimate = ceil(CGFloat(characters)*13/(width-36))
        let desired = min(248,max(86,measured ?? max(101,76+estimate*23)))
        let below = max(rect.maxY,bar.maxY)+10
        let above = min(rect.minY,bar.minY)-10
        let card: CGRect
        if below+desired+10 <= viewport.height || (below+96 <= viewport.height && above < desired+10) {
            card = CGRect(x:x,y:below,width:width,height:min(desired,viewport.height-below-10))
        } else if above >= 96 {
            let height = min(desired,above-10)
            card = CGRect(x:x,y:above-height,width:width,height:height)
        } else {
            // A tall selection may still leave room beside it.
            let right = viewport.width-rect.maxX-22
            let left = rect.minX-22
            let sideWidth = min(width,max(left,right))
            guard sideWidth>=310 else { return nil }
            let sideX = right>=left ? rect.maxX+10 : rect.minX-sideWidth-10
            let sideBar = CGRect(x:sideX+(sideWidth-310)/2,y:12,width:310,height:42)
            let sideCard = CGRect(x:sideX,y:64,width:sideWidth,height:desired)
            return Self(selected:rect,toolbar:sideBar,card:sideCard,viewport:viewport)
        }
        return Self(selected:rect,toolbar:bar,card:card,viewport:viewport)
    }
}

struct InlineTranslation: Identifiable {
    let id = UUID()
    let phrase: String
    let page: Int
    var layout: TranslationLayout
    var measured: CGFloat?
}

extension Reader {
    func scheduleSelectionFollow() {
        guard selectionAnchor != nil, palette != nil || inline != nil, !followScheduled else { return }
        followScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.followScheduled = false
            guard let anchor = self.selectionAnchor, !self.home, !self.restoring else { return }
            if var item = self.inline {
                let rect = anchor.rect(in:self.view)
                guard rect != item.layout.selected || item.layout.viewport != self.view.bounds.size,
                      let layout = TranslationLayout.place(source:rect,viewport:self.view.bounds.size,
                        characters:item.phrase.count,measured:item.measured) else { return }
                item.layout = layout
                self.inline = item
            } else if let old = self.palette {
                let point = anchor.palette(in:self.view)
                if old != point { self.palette = point }
            }
        }
    }
    func inlinePlacement(_ selection:PDFSelection, phrase:String, page:Int) -> InlineTranslation? {
        guard let anchor = selectionAnchor ?? SelectionAnchor(selection,in:view),
              let layout = TranslationLayout.place(source:anchor.rect(in:view),viewport:view.bounds.size,characters:phrase.count) else { return nil }
        return InlineTranslation(phrase:phrase,page:page,layout:layout)
    }
    func hideInline(cancel:Bool = true) {
        assistant.cancelScheduled()
        guard let current = inline else { return }
        inline = nil
        if cancel && assistant.translating && assistant.source==current.phrase { assistant.stopTranslation() }
    }
    func fitInline(resultID:String, height:CGFloat) {
        guard var item = inline, let reply = assistant.result, reply.complete,
              reply.id.uuidString == resultID, reply.prompt == item.phrase,
              height.isFinite, height>0,
              let layout = TranslationLayout.place(source:item.layout.selected,
                    viewport:item.layout.viewport,characters:item.phrase.count,measured:ceil(height)+54) else { return }
        item.measured = ceil(height)+54
        item.layout = layout
        inline = item
    }
    func closeTranslation() {
        hideInline()
        clearSelection()
    }
    func expandTranslation() {
        hideInline(cancel:false)
        palette = nil
        showPanel(.translation)
    }
}

struct InlineResult: View {
    let reader:Reader
    @ObservedObject var ai:Assistant
    let item:InlineTranslation?
    @State private var copied = false
    var reply: Exchange? { ai.result?.prompt == item?.phrase ? ai.result : nil }
    var error: String { reply?.failure ?? ai.status }
    func copy() {
        guard let answer = reply?.output, !answer.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(answer,forType:.string)
        copied = true
        let id = item?.id
        DispatchQueue.main.asyncAfter(deadline:.now()+1.2) {
            if reader.inline?.id == id { copied = false }
        }
    }
    func header(_ item:InlineTranslation) -> some View {
        HStack(spacing:4) {
            TranslateSymbol().font(.system(size:13,weight:.semibold)).foregroundStyle(Color.pine)
                .frame(width:21,height:21).background(Color(0xDFEEE6),in:RoundedRectangle(cornerRadius:6))
            Text(ai.prefs.language).font(.system(size:12,weight:.medium)).foregroundStyle(Color.pine).padding(.leading,3)
            if ai.translating { ProgressView().controlSize(.mini).padding(.leading,5) }
            Spacer()
            if !error.isEmpty {
                Button(tr("重试")) { ai.translate(item.phrase,page:item.page) }.font(.system(size:12)).buttonStyle(.plain).foregroundStyle(Color.pine)
            }
            Glyph(copied ? "checkmark" : "doc.on.doc",copied ? tr("已复制") : tr("复制译文"),size:13) { copy() }
                .disabled(reply?.output.isEmpty != false)
            Glyph("sidebar.right",tr("在翻译栏中查看"),size:14) { reader.expandTranslation() }
            Glyph("xmark",tr("关闭译文  Esc"),size:12) { reader.closeTranslation() }
        }.padding(.leading,14).padding(.trailing,8).frame(height:36)
    }
    var body: some View {
        // Keep a single local Markdown/KaTeX view warm only while auto-translate
        // is enabled. Clearing a selection clears its contents as well.
        if ai.prefs.auto && ai.prefs.configured {
            let rect = item?.layout.card ?? CGRect(x:0,y:0,width:410,height:101)
            let hasText = reply?.output.isEmpty == false
            VStack(spacing:0) {
                if let item { header(item) }
                ZStack(alignment:.topLeading) {
                    Typeset(reader:reader,rows:reply.map { [$0] } ?? [],translation:true,compact:true)
                        .opacity(hasText ? 1 : 0)
                        .allowsHitTesting(hasText)
                    if item != nil && !hasText {
                        ScrollView {
                            Text(error.isEmpty ? tr("正在翻译…") : error)
                                .font(.system(size:13)).foregroundStyle(error.isEmpty ? Color.muted : Color(0x975533))
                                .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,15)
                        }
                    }
                }
            }
            .padding(.bottom,5)
            .frame(width:rect.width,height:rect.height)
            .background(Color(0xFCFDFC))
            .clipShape(RoundedRectangle(cornerRadius:13))
            .overlay(RoundedRectangle(cornerRadius:13).stroke(Color(0xD5E3DC),lineWidth:1))
            .shadow(color:Color.black.opacity(0.11),radius:7,y:2)
            .position(x:rect.midX,y:rect.midY)
            .opacity(item == nil ? 0 : 1)
            .allowsHitTesting(item != nil)
            .accessibilityHidden(item == nil)
            .onChange(of:item?.id) { _,_ in copied = false }
            .onDisappear { if !ai.prefs.auto { reader.hideInline() } }
        }
    }
}
