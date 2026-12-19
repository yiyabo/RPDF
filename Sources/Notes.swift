import SwiftUI
import PDFKit

struct Swatches: View {
    let selected: Tint?
    var choose: (Tint)->Void
    var body: some View {
        HStack(spacing:7) {
            ForEach(Tint.allCases,id:\.self) { tint in
                Button { choose(tint) } label: {
                    Circle().fill(tint.dot).frame(width:18,height:18)
                        .overlay(Circle().stroke(.black.opacity(0.05),lineWidth:1))
                        .padding(3)
                        .overlay(Circle().stroke(selected==tint ? tint.dot : .clear,lineWidth:1.5))
                }.buttonStyle(.plain).help(tint.label).accessibilityLabel(tint.label)
            }
        }
    }
}
struct SelectionBar: View {
    @ObservedObject var r: Reader
    var body: some View {
        HStack(spacing:2) {
            Swatches(selected:nil) { r.highlight($0) }
            VRule()
            Button { r.translateSelection() } label: {
                TranslateSymbol().font(.system(size:14,weight:.semibold)).foregroundStyle(Color.pine)
                    .frame(width:24,height:23).background(Color.fog,in:RoundedRectangle(cornerRadius:6))
            }.buttonStyle(.plain).help(tr("翻译选文  ⇧⌘T")).padding(.horizontal,3)
            Glyph("sparkles",tr("用 AI 解释选文"),size:15) { r.askSelected() }
            Glyph("square.and.pencil",tr("批注  ⌘N")) { r.note() }
            Glyph("doc.on.doc",tr("拷贝  ⌘C"),size:14) { r.view.copy(nil); r.clearSelection() }
        }
        .padding(.horizontal,10).padding(.vertical,6)
        .background(.white,in:RoundedRectangle(cornerRadius:12))
        .overlay(RoundedRectangle(cornerRadius:12).stroke(.black.opacity(0.09)))
        .shadow(color:.black.opacity(0.16),radius:8,y:3)
    }
}
struct MarkRow: View {
    @ObservedObject var r: Reader
    let m: Mark
    @State private var hover = false
    var body: some View {
        VStack(alignment:.leading,spacing:11) {
            HStack(spacing:7) {
                Circle().fill(m.tint.dot).frame(width:9,height:9)
                Text(pageLabel(m.page+1)).font(.system(size:12,weight:.medium))
                Spacer()
                Menu {
                    Button(tr("编辑标注…"),systemImage:"square.and.pencil") { r.edit(m) }
                    Button(tr("定位原文"),systemImage:"scope") { r.jump(m) }
                    if !m.quote.isEmpty {
                        Button(tr("拷贝摘录"),systemImage:"doc.on.doc") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(m.quote,forType:.string)
                        }
                    }
                    Divider()
                    Button(m.removalLabel+"…",systemImage:"trash",role:.destructive) { r.removal = .mark(m) }
                } label: { Image(systemName:"ellipsis").frame(width:20,height:17) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }.foregroundStyle(Color.muted)
            if !m.quote.isEmpty {
                Text(m.quote).lineLimit(5).lineSpacing(5).font(.system(size:13.5,weight:.medium))
                    .fixedSize(horizontal:false,vertical:true)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .padding(.leading,11)
                    .overlay(alignment:.leading) { Capsule().fill(m.tint.dot).frame(width:3) }
            }
            if !m.text.isEmpty {
                Text(m.text).lineSpacing(5).font(.system(size:13)).foregroundStyle(Color(0x65706F))
                    .lineLimit(7).fixedSize(horizontal:false,vertical:true)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .onTapGesture { r.edit(m) }.help(tr("编辑批注"))
            }
        }.foregroundStyle(Color.ink).padding(.vertical,15).padding(.horizontal,12)
        .background(r.focusedMark==m.id ? Color(0xEFF5F2) : hover ? Color(0xF5F7F6) : .clear,
                    in:RoundedRectangle(cornerRadius:9))
        .contentShape(Rectangle()).onTapGesture { r.jump(m) }
        .onHover { hover = $0 }
        .contextMenu {
            Button(tr("编辑标注…")) { r.edit(m) }
            Button(m.removalLabel+"…",role:.destructive) { r.removal = .mark(m) }
        }
    }
}
struct PageRail: View {
    @ObservedObject var r: Reader
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:4) {
                Spacer()
                Button { r.showHome() } label: {
                    HStack(spacing:5) {
                        Image(systemName:"chevron.left").font(.system(size:11,weight:.semibold))
                        Text(tr("文库")).fontWeight(.medium)
                    }.padding(.horizontal,7).frame(height:28).background(Color.fog,in:RoundedRectangle(cornerRadius:7))
                        .foregroundStyle(Color.pine)
                }.buttonStyle(.plain).help(tr("返回文库  ⌘B"))
                Glyph("sidebar.left",tr("隐藏页面  ⌘1"),size:15) { r.shelf.left = false; r.saveLater() }
            }.padding(.trailing,10).frame(height:54)
            Rule()
            HStack {
                Text(tr("页面")).font(.system(size:13,weight:.semibold))
                Spacer()
                Text(pageCountLabel(r.active?.pages ?? 0)).font(.system(size:11)).foregroundStyle(Color.muted)
            }.padding(.horizontal,20).frame(height:46)
            if let book = r.active, !r.locked {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing:17) {
                            ForEach(0..<book.pages,id:\.self) { i in
                                Button { r.go(i) } label: {
                                    VStack(spacing:9) {
                                        Miniature(url:r.storage.url(book.id),page:i,width:117,height:164)
                                            .overlay(RoundedRectangle(cornerRadius:5).stroke(r.page==i ? Color.pine : .clear,lineWidth:2).padding(-3))
                                        Text("\(i+1)").font(.system(size:11.5,weight:.medium)).monospacedDigit()
                                            .foregroundStyle(r.page==i ? Color.pine : .muted)
                                    }.frame(maxWidth:.infinity)
                                }.buttonStyle(.plain).id(i)
                            }
                        }.padding(.top,6).padding(.bottom,20)
                    }.onAppear { proxy.scrollTo(r.page,anchor:.center) }
                    .onChange(of:r.page) { _,pos in proxy.scrollTo(pos) }
                }.id(book.id)
            } else { Spacer() }
        }.frame(width:190).background(Color(0xF6F7F5))
    }
}
struct Inspector: View {
    @ObservedObject var r: Reader
    @State private var start: CGFloat?
    func tab(_ panel: SidePanel) -> some View {
        let active = r.panel == panel
        return Button { r.panel = panel } label: {
            HStack(spacing:6) {
                Image(systemName:panel == .ask ? "sparkles" : panel == .translation ? "character.bubble" : "highlighter")
                    .font(.system(size:13,weight:.medium))
                Text(panel == .ask ? tr("AI 问答") : panel.label).font(.system(size:13,weight:active ? .semibold : .regular))
                if panel == .notes { Text("\(r.active?.marks.count ?? 0)").font(.system(size:11,weight:.medium)).monospacedDigit() }
            }.foregroundStyle(active ? Color.pine : Color.muted)
            .frame(maxWidth:.infinity).frame(height:46)
            .overlay(alignment:.bottom) { Capsule().fill(active ? Color.pine : .clear).frame(width:66,height:2) }
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    var notes: some View {
        VStack(spacing:0) {
            if r.marks.isEmpty {
                Spacer()
                Image(systemName:"highlighter").font(.system(size:28,weight:.light)).foregroundStyle(Color.pine)
                Text(tr("还没有标注")).font(.headline).padding(.top,13)
                Text(tr("选中文字划重点，或按 ⌘N\n给当前页写批注。")).font(.system(size:12)).lineSpacing(4)
                    .multilineTextAlignment(.center).foregroundStyle(Color.muted).padding(.top,6)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing:3) {
                            ForEach(r.marks) { m in
                                MarkRow(r:r,m:m).id(m.id)
                                if m.id != r.marks.last?.id { Rule().padding(.horizontal,12) }
                            }
                        }.padding(.horizontal,10).padding(.vertical,7)
                    }.onChange(of:r.focusedMark) { _,id in if let id { proxy.scrollTo(id) } }
                    .onAppear { if let id = r.focusedMark { proxy.scrollTo(id) } }
                }
            }
            Rule()
            Button { r.note() } label: {
                HStack(spacing:8) {
                    Image(systemName:"square.and.pencil").font(.system(size:14))
                    Text(tr("写批注")).fontWeight(.medium)
                    Spacer()
                    Text("⌘N").font(.system(size:11)).foregroundStyle(Color.muted)
                }.padding(.horizontal,21).frame(height:52).foregroundStyle(Color.pine).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:0) { tab(.ask); tab(.translation); tab(.notes) }.padding(.horizontal,8)
            Rule()
            if r.panel == .notes { notes }
            else { AIWorkspace(r:r,ai:r.assistant) }
        }.background(Color(0xFCFDFC))
        .overlay(alignment:.leading) {
            Color.clear.frame(width:6).contentShape(Rectangle())
                .onHover { inside in if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
                .gesture(DragGesture(minimumDistance:1,coordinateSpace:.global).onChanged { g in
                    if start == nil { start = r.sideWidth }
                    r.sideWidth = max(304,min(580,(start ?? 338)-g.translation.width))
                }.onEnded { _ in start = nil })
        }
    }
}

struct NameForm: View {
    @ObservedObject var r: Reader
    var group: Grouping?
    var book: Book?
    var assign: UUID?
    @State var name = ""
    @State var color = 0
    @FocusState var focused: Bool
    var value: String { name.trimmingCharacters(in:.whitespacesAndNewlines) }
    var duplicate: Bool { book == nil && r.shelf.folders.contains { $0.parent == group?.parent && $0.name == value && $0.id != group?.id } }
    var body: some View {
        VStack(alignment:.leading,spacing:19) {
            Text(book != nil ? tr("重命名文档") : group == nil ? tr("新建分组") : tr("编辑分组")).font(.title3.bold())
            TextField(book == nil ? tr("分组名称") : tr("文档名称"),text:$name)
                .textFieldStyle(.roundedBorder).controlSize(.large).focused($focused)
            if book == nil {
                HStack(spacing:14) {
                    ForEach(Grouping.colors.indices,id:\.self) { i in
                        Button { color = i } label: {
                            Image(systemName:"folder.fill").font(.system(size:19))
                                .foregroundStyle(Color(Grouping.colors[i])).padding(6)
                                .background(i == color ? Color.black.opacity(0.07) : .clear,in:RoundedRectangle(cornerRadius:7))
                        }.buttonStyle(.plain)
                    }
                }
            }
            HStack {
                if duplicate { Text(tr("已有同名分组")).foregroundStyle(.red).font(.caption) }
                Spacer()
                Button(tr("取消")) { r.form = nil }.keyboardShortcut(.cancelAction)
                Button(tr("保存")) {
                    if let book { r.update(book.id){ $0.title = value }; r.form = nil; r.save() }
                    else { r.storeGroup(group,name:value,color:color,assign:assign) }
                }.keyboardShortcut(.defaultAction).disabled(value.isEmpty || duplicate)
            }
        }.padding(24).frame(width:360)
        .onAppear { name = group?.name ?? book?.title ?? ""; color = group?.color ?? (r.shelf.folders.count % Grouping.colors.count); focused = true }
    }
}
struct NoteForm: View {
    @ObservedObject var r: Reader
    @State var mark: Mark
    @FocusState var focused: Bool
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text(mark.isPageNote ? tr("页面批注") : tr("文字标注")).font(.title3.bold())
                Spacer()
                Text(pageLabel(mark.page+1)).foregroundStyle(Color.muted)
            }
            if !mark.quote.isEmpty {
                ScrollView {
                    Text(mark.quote).lineSpacing(5).frame(maxWidth:.infinity,alignment:.leading)
                        .textSelection(.enabled)
                }.frame(maxHeight:92).padding(.leading,12)
                    .overlay(alignment:.leading) { Capsule().fill(mark.tint.dot).frame(width:3) }
            }
            Swatches(selected:mark.tint) { mark.tint = $0 }
            TextEditor(text:$mark.text).font(.system(size:14)).lineSpacing(4).scrollContentBackground(.hidden)
                .focused($focused).padding(9).frame(height:126)
                .background(.white,in:RoundedRectangle(cornerRadius:8))
                .overlay(RoundedRectangle(cornerRadius:8).stroke(Color.divider))
                .overlay(alignment:.topLeading) {
                    if mark.text.isEmpty { Text(tr("写下你的想法…")).foregroundStyle(.tertiary).padding(.leading,14).padding(.top,10).allowsHitTesting(false) }
                }
            HStack {
                if r.items[mark.id] != nil {
                    Button(mark.removalLabel,role:.destructive) {
                        r.form = nil
                        let target = mark
                        DispatchQueue.main.asyncAfter(deadline:.now()+0.2) { r.removal = .mark(target) }
                    }.buttonStyle(.plain).foregroundStyle(.red)
                }
                Spacer()
                Button(tr("取消")) { r.form = nil }.keyboardShortcut(.cancelAction)
                Button(tr("保存")) { r.commit(mark) }
                    .keyboardShortcut(.return,modifiers:.command)
                    .buttonStyle(.borderedProminent)
                    .help(tr("保存  ⌘↩")).disabled(mark.isPageNote && mark.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).frame(width:440)
        .onAppear { focused = true }
    }
}
