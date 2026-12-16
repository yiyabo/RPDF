import SwiftUI
import PDFKit
import UniformTypeIdentifiers

struct PDFCanvas: NSViewRepresentable {
    let r: Reader
    func makeNSView(context:Context) -> NSView {
        let container = NSView()
        let v = r.view
        v.frame = container.bounds
        v.autoresizingMask = [.width,.height]
        container.addSubview(v)
        return container
    }
    func updateNSView(_ nsView:NSView,context:Context) {}
}
struct PageControls: View {
    @ObservedObject var r: Reader
    @State var entry = ""
    @FocusState var editing: Bool
    var count: Int { r.active?.pages ?? 0 }
    var body: some View {
        HStack(spacing:3) {
            Glyph("chevron.left",tr("上一页  ⌘←"),size:13) { r.go(r.page-1) }.disabled(r.page==0)
            TextField("",text:$entry).textFieldStyle(.plain).multilineTextAlignment(.center)
                .monospacedDigit().focused($editing).frame(width:count > 999 ? 46 : 35,height:25)
                .background(Color.white,in:RoundedRectangle(cornerRadius:6))
                .overlay(RoundedRectangle(cornerRadius:6).stroke(editing ? Color.pine : Color(0xDDE1DF)))
                .onAppear { entry = "\(r.page+1)" }
                .onChange(of:r.page) { _,p in entry = "\(p+1)" }
                .onChange(of:r.focusPage) { _,_ in editing = true }
                .onChange(of:editing) { _,e in if !e { entry = "\(r.page+1)" } }
                .onSubmit {
                    if let n = Int(entry) { r.go(n-1) }
                    entry = "\(r.page+1)"; editing = false
                }.onExitCommand { editing = false }.help(tr("跳到指定页  ⌘L"))
            Text("/").foregroundStyle(Color(0xA0AAA6)).padding(.horizontal,3)
            Text("\(count)").monospacedDigit().foregroundStyle(Color.muted)
            Glyph("chevron.right",tr("下一页  ⌘→"),size:13) { r.go(r.page+1) }.disabled(r.page+1>=count)
        }.fixedSize()
    }
}
struct ZoomControls: View {
    @ObservedObject var r: Reader
    var body: some View {
        HStack(spacing:0) {
            Glyph("minus",tr("缩小  ⌘−"),size:13) { r.zoom(r.view.scaleFactor/1.15) }
            Menu {
                Button(tr("自动缩放")) { r.zoom(nil,auto:true) }
                Button(tr("适合宽度  ⌘0")) { r.zoom(nil) }
                Button(tr("显示整页")) { r.fitPage() }
                Divider()
                ForEach([50,75,100,125,150,200,300],id:\.self) { p in
                    Button("\(p)%") { r.zoom(CGFloat(p)/100) }
                }
            } label: {
                Text("\(r.scale)%").font(.system(size:12,weight:.medium)).monospacedDigit().frame(width:44)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(tr("缩放选项"))
            Glyph("plus",tr("放大  ⌘+"),size:13) { r.zoom(r.view.scaleFactor*1.15) }
        }.fixedSize()
    }
}
struct TopBar: View {
    @ObservedObject var r: Reader
    var width: CGFloat
    var body: some View {
        HStack(spacing:6) {
            if !r.shelf.left {
                Spacer().frame(width:63)
                Glyph("books.vertical",tr("返回文库  ⌘B")) { r.showHome() }
                Glyph("sidebar.left",tr("显示页面  ⌘1")) { r.shelf.left = true; r.saveLater() }
            }
            if let b = r.active {
                Menu { BookMenu(r:r,book:b) } label: {
                    HStack(spacing:7) {
                        Text(b.title).lineLimit(1).truncationMode(.middle).font(.system(size:14,weight:.semibold))
                            .foregroundStyle(Color.ink)
                        Image(systemName:"chevron.down").font(.system(size:9,weight:.bold)).foregroundStyle(Color.muted)
                    }.contentShape(Rectangle())
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize(horizontal:false,vertical:true)
                    .frame(maxWidth:212,alignment:.leading).help(b.title + tr(" · 文档选项"))
            } else { Text(applicationName).font(.headline) }
            Spacer(minLength:0)
            if r.pdf != nil && !r.locked {
                PageControls(r:r)
                VRule()
                ZoomControls(r:r)
                if width>838 {
                    Glyph("arrow.left.and.right.square",tr("适合宽度  ⌘0"),size:16) { r.zoom(nil) }
                }
                Spacer(minLength:3)
                HStack(spacing:4) {
                    HStack(spacing:0) {
                        Glyph("highlighter",r.annotating ? tr("关闭连续高亮") : tr("高亮选文或开启连续高亮  ⇧⌘H"),active:r.annotating,size:16) { r.highlight(r.tint) }
                            .overlay(alignment:.bottom) { Capsule().fill(r.tint.dot).frame(width:18,height:3).allowsHitTesting(false) }
                        Menu {
                            ForEach(Tint.allCases,id:\.self) { c in
                                Button((r.tint==c ? "✓  " : "")+c.label) { r.tint = c; if r.selection != nil { r.highlight(c) } }
                            }
                        } label: {
                            Image(systemName:"chevron.down").font(.system(size:9,weight:.semibold)).frame(width:11,height:24)
                        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(tr("高亮颜色"))
                    }
                    Glyph("square.and.pencil",tr("写批注  ⌘N"),size:16) { r.note() }
                    VRule()
                    if width > 936 { TranslationAction(reader:r,job:r.translation,compact:true) }
                    Glyph("magnifyingglass",tr("文内搜索  ⌘F"),active:r.searchOpen,size:15) {
                        if r.searchOpen { r.closeSearch() } else { r.showSearch() }
                    }
                    if width>805 {
                        Glyph(r.shelf.left || r.shelf.right ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left",tr("切换专注阅读  ⇧⌘F"),size:14) { r.toggleFocus() }
                    }
                    Glyph("sidebar.right",tr("AI、翻译与标注  ⌘2"),active:r.shelf.right,size:16) { r.shelf.right.toggle(); r.saveLater() }
                }.fixedSize()
            }
        }.padding(.horizontal,17).frame(height:54).background(Color(0xFCFDFC))
    }
}
struct FindBox: View {
    @ObservedObject var r: Reader
    @FocusState var focus: Bool
    var body: some View {
        HStack(spacing:4) {
            Image(systemName:"magnifyingglass").foregroundStyle(Color.muted)
            TextField(tr("在文档中查找"),text:$r.term).focused($focus).textFieldStyle(.plain).frame(width:156)
                .onSubmit { r.showHit(1) }.onExitCommand { r.closeSearch() }
            if r.searching { ProgressView().controlSize(.small) }
            if !r.term.isEmpty {
                Text(r.hits.isEmpty ? "0" : "\(r.hit+1)/\(r.hits.count)").font(.caption.monospacedDigit()).foregroundStyle(Color.muted)
            }
            Glyph("chevron.up",tr("上一个"),size:12) { r.showHit(-1) }.disabled(r.hits.isEmpty)
            Glyph("chevron.down",tr("下一个"),size:12) { r.showHit(1) }.disabled(r.hits.isEmpty)
            VRule()
            Glyph("xmark",tr("关闭搜索"),size:12) { r.closeSearch() }
        }.padding(.leading,13).padding(.trailing,5).padding(.vertical,5)
            .background(.white,in:RoundedRectangle(cornerRadius:11))
            .shadow(color:.black.opacity(0.16),radius:9,y:2)
            .onAppear { focus = true; r.find() }
            .onChange(of:r.focusSearch) { _,_ in focus = true }
            .onChange(of:r.term) { _,_ in r.find() }
    }
}
struct ReadingArea: View {
    @ObservedObject var r: Reader
    @State var password = ""
    var body: some View {
        GeometryReader { g in
            ZStack {
                Color(0xE9ECEB)
                PDFCanvas(r:r)
                    .frame(width:g.size.width,height:g.size.height)
                    .onChange(of:g.size) { _,_ in r.scheduleSelectionFollow() }
                    .onChange(of:g.size.width,initial:true) { _,w in r.resize(w) }
                    .opacity(r.pdf==nil || r.locked ? 0 : 1)
                if r.pdf == nil {
                    VStack(spacing:18) {
                        Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:88,height:88)
                        Text(applicationName).font(.system(size:25,weight:.semibold))
                        Text(tr("将 PDF 拖到这里，或按 ⌘O 导入")).foregroundStyle(Color.muted)
                        Button(tr("选择 PDF…")) { r.pickFiles() }.controlSize(.large).buttonStyle(.borderedProminent)
                    }
                } else if r.locked {
                    VStack(spacing:18) {
                        Image(systemName:"lock").font(.largeTitle)
                        Text(tr("此文档需要密码")).font(.headline)
                        SecureField(tr("输入文档密码"),text:$password).frame(width:220).onSubmit { unlock() }
                        Button(tr("打开")) { unlock() }.buttonStyle(.borderedProminent)
                    }
                }
                if r.annotating {
                    VStack {
                        Spacer()
                        Button {
                            r.annotating = false
                        } label: {
                            HStack(spacing:9) {
                                Circle().fill(r.tint.dot).frame(width:11,height:11)
                                Text(tr("连续高亮")).font(.system(size:12,weight:.medium))
                                Image(systemName:"xmark").font(.caption)
                            }.padding(.vertical,9).padding(.horizontal,15).background(.white,in:Capsule()).shadow(color:.black.opacity(0.16),radius:6,y:1)
                        }.buttonStyle(.plain).padding(.bottom,22)
                    }
                }
                if let p = r.palette {
                    let bar = r.inline?.layout.toolbar
                    SelectionBar(r:r).position(x:bar?.midX ?? max(163,min(p.x,g.size.width-163)),
                                                y:bar?.midY ?? max(29,min(p.y,g.size.height-30)))
                }
                if !r.home && !r.locked && r.pdf != nil {
                    InlineResult(reader:r,ai:r.assistant,item:r.inline)
                }
            }
            .overlay(alignment:.topTrailing) {
                if r.searchOpen { FindBox(r:r).padding(13) }
            }.clipped()
        }
    }
    func unlock() { if let id = r.activeID { r.open(id,password:password) }; password = "" }
}
struct Root: View {
    @ObservedObject var r: Reader
    @State private var dropping = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var navigation: Animation {
        if reduceMotion { return .easeInOut(duration:0.18) }
        return .timingCurve(0.33,0.02,0.23,1,duration:r.home ? 0.40 : 0.52)
    }
    var body: some View {
        GeometryReader { geo in
            HStack(spacing:0) {
                if r.shelf.left {
                    PageRail(r:r)
                    Color.divider.frame(width:1)
                }
                VStack(spacing:0) {
                    TopBar(r:r,width:geo.size.width-(r.shelf.left ? 191 : 0))
                    Rule()
                    HStack(spacing:0) {
                        ReadingArea(r:r)
                        if r.shelf.right && !r.locked && r.active != nil {
                            Color.divider.frame(width:1)
                            Inspector(r:r)
                                .frame(width:min(r.sideWidth,max(304,geo.size.width-(r.shelf.left ? 191 : 0)-420)))
                        }
                    }
                }
            }
            .allowsHitTesting(!r.home).accessibilityHidden(r.home)
            // Keep the PDFKit tiles at their final pixel size throughout navigation.
            .transaction { $0.animation = nil }
            .overlay { Color(0xEFF2EF).opacity(r.home ? 0.9 : 0).allowsHitTesting(false) }
            .overlay {
                if r.home {
                    LibraryHome(r:r)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with:.scale(scale:1.035)))
                }
            }
            .animation(navigation,value:r.home)
            .clipped()
            .background(Color.white).foregroundStyle(Color.ink).tint(Color.pine)
            .background(ModelSheet(ai:r.assistant))
            .background(TranslationSheet(reader:r,job:r.translation))
            .overlay {
                if dropping {
                    RoundedRectangle(cornerRadius:15).fill(Color.pine.opacity(0.09))
                        .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(Color.pine,style:StrokeStyle(lineWidth:2,dash:[7,4])))
                        .padding(8).allowsHitTesting(false)
                }
            }
        }
        .ignoresSafeArea()
        .dropDestination(for:URL.self) { urls,_ in r.accept(urls); return true } isTargeted: { dropping = $0 }
        .sheet(item:$r.form) { form in
            Group {
                switch form {
                case .group(let group,let id): NameForm(r:r,group:group,assign:id)
                case .rename(let book): NameForm(r:r,book:book)
                case .note(let mark): NoteForm(r:r,mark:mark)
                }
            }.tint(Color.pine)
        }
        .alert(item:$r.removal) { item in
            Alert(title:Text(item.title),message:Text(item.detail),primaryButton:.destructive(Text(tr("确认移除"))) { r.remove(item) },secondaryButton:.cancel(Text(tr("取消"))))
        }
        .alert(applicationName,isPresented:Binding(get:{r.notice != nil},set:{ if !$0 { r.notice = nil } })) {
            Button(tr("好")) { r.notice = nil }
        } message: { Text(r.notice?.message ?? "") }
        .environment(\.locale,Locale(identifier:r.language.code))
    }
}

struct ModelSheet: View {
    @ObservedObject var ai: Assistant
    var body: some View {
        Color.clear.frame(width:0,height:0)
            .sheet(isPresented:$ai.setting) { ModelSettings(ai:ai).tint(Color.pine) }
    }
}
