import PDFKit
import SwiftUI
import UniformTypeIdentifiers

private struct TranslationPDF: NSViewRepresentable {
    let pdf:PDFView
    func makeNSView(context:Context)->PDFView { pdf }
    func updateNSView(_ view:PDFView,context:Context) {}
}

struct TranslationPreview: View {
    let folder: URL
    let title: String
    @State private var parallel: Bool
    @State private var view = PDFView()
    @State private var current: Int
    @State private var pages = 0
    @State private var failure = ""
    init(folder:URL,title:String,parallel:Bool,initial:Int) {
        self.folder=folder;self.title=title
        _parallel = State(initialValue:parallel); _current=State(initialValue:initial)
    }
    private var file:URL {folder.appendingPathComponent(parallel ? "Parallel.pdf" : "Translation.pdf")}
    private func showPage(_ index:Int) {
        guard let doc=view.document, let page=doc.page(at:max(0,min(doc.pageCount-1,index))) else {return}
        let bounds=page.bounds(for:.cropBox)
        view.go(to:PDFDestination(page:page,at:NSPoint(x:bounds.minX,y:bounds.maxY)))
    }
    private func load() {
        guard let doc=PDFDocument(url:file) else { failure=tr("无法打开译本。","Unable to open the translation."); return }
        let index=current
        view.displayMode = .singlePageContinuous
        view.displayBox = .cropBox;view.displaysPageBreaks = true
        view.backgroundColor=NSColor(rgb:0xE9ECEB)
        view.document=doc;view.autoScales=true
        pages=doc.pageCount
        DispatchQueue.main.async {showPage(index)}
    }
    private func save() {
        let url = file
        let dialog=NSSavePanel()
        dialog.allowedContentTypes=[.pdf]
        dialog.nameFieldStringValue=title+(parallel ? tr("-双语对照","-bilingual") : tr("-译文","-translated"))+".pdf"
        guard let window=view.window else {return}
        dialog.beginSheetModal(for:window) { action in
            guard action == .OK,let to=dialog.url else { return }
            do {
                let data=try Data(contentsOf:url,options:.mappedIfSafe)
                try data.write(to:to,options:.atomic)
            }catch {failure=error.localizedDescription}
        }
    }
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:12) {
                Picker("",selection:$parallel) {
                    Text(tr("译文","Translation")).tag(false)
                    Text(tr("双语对照","Side by side")).tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width:186)
                Spacer()
                Glyph("chevron.left",tr("上一页","Previous page")){showPage(current-1)}.disabled(current<1)
                Text("\(current+1) / \(pages)").monospacedDigit().font(.callout)
                Glyph("chevron.right",tr("下一页","Next page")){showPage(current+1)}.disabled(current+1>=pages)
                VRule()
                Glyph("minus",tr("缩小","Zoom out")){view.zoomOut(nil)}
                Glyph("arrow.left.and.right.square",tr("适合宽度","Fit width")){view.autoScales=true}
                Glyph("plus",tr("放大","Zoom in")){view.zoomIn(nil)}
                Spacer()
                Button {NSWorkspace.shared.activateFileViewerSelecting([folder.appendingPathComponent("Translation.tex")])} label: {
                    Label("LaTeX",systemImage:"folder")
                }.help(tr("在访达中查看源文件与配图","Show source and figure files in Finder"))
                Button { save() } label:{Label(tr("导出 PDF","Export PDF"),systemImage:"square.and.arrow.up")}
                    .buttonStyle(.borderedProminent)
            }.padding(.horizontal,16).frame(height:52).background(Color(0xFAFCFB))
            Divider()
            TranslationPDF(pdf:view).onAppear{load()}
              .onChange(of:parallel){_,_ in load()}
              .onReceive(NotificationCenter.default.publisher(for:.PDFViewPageChanged,object:view)) { _ in
                  if let doc=view.document,let page=view.currentPage {
                      let n=doc.index(for:page)
                      if n>=0 && n<doc.pageCount {current=n}
                  }
              }
        }.frame(minWidth:670,minHeight:440).tint(Color.pine)
          .alert(applicationName,isPresented:Binding(get:{!failure.isEmpty},set:{if !$0 {failure=""}})){Button(tr("好","OK")){failure=""}} message:{Text(failure)}
    }
}
