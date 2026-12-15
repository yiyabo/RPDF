import SwiftUI

struct ModelSettings: View {
    @ObservedObject var ai: Assistant
    @State private var profile = Profile(.deepseek)
    @State private var key = ""
    @State private var erase = false
    @State private var info = ""
    @State private var success = false
    @State private var testing = false
    @State private var task: Task<Void,Never>?
    var stored:Bool {
        let p = ai.prefs.profile(profile.vendor)
        return p.hasKey && (try? p.destination()) == (try? profile.destination())
    }
    func select(_ vendor:Vendor) {
        profile = ai.prefs.profile(vendor)
        key = ""; erase = false; info = ""
    }
    func save() {
        do {
            try ai.configure(profile,key:key,erase:erase)
            ai.setting = false
        } catch { info = error.localizedDescription; success = false }
    }
    func test() {
        do {
            let c = try ai.connection(profile,key:key,erase:erase)
            info = ""; testing = true
            task = Task { @MainActor in
                defer { testing = false }
                do {
                    _ = try await c.run([["role":"user","content":"Reply with OK."]]) { _ in }
                    try Task.checkCancellation()
                    info = tr("连接成功，可以保存使用。"); success = true
                } catch { if !Task.isCancelled { info = error.localizedDescription; success = false } }
            }
        } catch { info = error.localizedDescription; success = false }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            HStack(spacing:11) {
                Image(systemName:"sparkles").font(.system(size:18)).foregroundStyle(Color.pine)
                    .frame(width:37,height:37).background(Color.fog,in:RoundedRectangle(cornerRadius:10))
                VStack(alignment:.leading,spacing:3) {
                    Text(tr("AI 模型设置")).font(.system(size:17,weight:.semibold))
                    Text(tr("文档问答和翻译共用此模型")).font(.caption).foregroundStyle(Color.muted)
                }
                Spacer()
            }
            Rule()
            Grid(alignment:.leading,horizontalSpacing:16,verticalSpacing:16) {
                GridRow {
                    Text(tr("供应商"))
                    Picker("",selection:Binding(get:{profile.vendor},set:select)) {
                        ForEach(Vendor.allCases,id:\.self) { vendor in Text(vendor.label).tag(vendor) }
                    }.labelsHidden().frame(maxWidth:.infinity)
                }
                GridRow {
                    Text(tr("接口地址"))
                    if profile.vendor == .custom {
                        TextField("https://example.com/v1",text:$profile.host)
                            .help(tr("填写兼容 OpenAI 的 Base URL，或完整的 /chat/completions 地址"))
                    } else {
                        Text(profile.vendor.endpoint).font(.system(size:12,design:.monospaced)).foregroundStyle(Color.muted)
                            .textSelection(.enabled).lineLimit(2)
                    }
                }
                GridRow {
                    Text(tr("模型 ID"))
                    HStack {
                        TextField(tr("填入服务商的模型名称"),text:$profile.model)
                        if !profile.vendor.models.isEmpty {
                            Menu(tr("预设")) {
                                ForEach(profile.vendor.models,id:\.self) { model in Button(model) { profile.model = model } }
                            }.fixedSize()
                        }
                    }
                }
                GridRow {
                    Text("API Key")
                    HStack {
                        SecureField(stored && !erase ? tr("已存入钥匙串，留空沿用") : profile.vendor == .custom ? tr("免密本地服务可留空") : tr("粘贴你的密钥"),text:$key)
                            .disabled(erase)
                        if stored { Button(erase ? tr("撤销移除") : tr("移除")) { erase.toggle(); key = "" }.controlSize(.regular) }
                    }
                }
                GridRow {
                    Text(tr("生成方式"))
                    Toggle(tr("流式显示回答"),isOn:$profile.stream).toggleStyle(.checkbox).controlSize(.regular)
                }
            }
            .controlSize(.large).textFieldStyle(.roundedBorder).disabled(testing)
            .onChange(of:profile) { _,_ in info = "" }
            .onChange(of:key) { _,_ in info = "" }
            if profile.vendor == .custom {
                Text(tr("支持 OpenAI Chat Completions 格式，可使用本机地址。更换地址后需要重新填写密钥。"))
                    .font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            }
            VStack(alignment:.leading,spacing:6) {
                Label(tr("使用自己的 API 额度"),systemImage:"lock.shield").fontWeight(.medium).foregroundStyle(Color.pine)
                Text(tr("问答会发送所选正文及近期对话。划词翻译发送选文，全文翻译按模式发送各页文字或图文。模型请求可能计费。","Chat sends the selected scope and recent messages. Selection translation sends a passage. Full translation sends page text or images and text. API charges may apply."))
                    .font(.system(size:12)).lineSpacing(4).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            }.padding(14).frame(maxWidth:.infinity,alignment:.leading).background(Color(0xF0F5F2),in:RoundedRectangle(cornerRadius:10))
            if !info.isEmpty { Text(info).font(.callout).foregroundStyle(success ? Color.pine : Color(0xB4583D)).fixedSize(horizontal:false,vertical:true) }
            HStack {
                Button(testing ? tr("停止测试") : tr("测试连接")) { if testing { task?.cancel() } else { test() } }.disabled(erase)
                Spacer()
                Button(tr("取消")) { ai.setting = false }.keyboardShortcut(.cancelAction)
                Button(erase ? tr("移除并保存") : tr("保存并使用")) { save() }.keyboardShortcut(.defaultAction).disabled(testing)
            }
        }.padding(25).frame(width:500).background(Color(0xFCFDFC))
        .onAppear { select(ai.prefs.selected) }.onDisappear { task?.cancel() }
    }
}

struct AIWorkspace: View {
    @ObservedObject var r: Reader
    @ObservedObject var ai: Assistant
    @FocusState private var writing: Bool
    var translating: Bool { r.panel == .translation }
    var ready: Bool { ai.prefs.configured }
    var toolbar: some View {
        HStack(spacing:6) {
            Button { ai.setting = true } label: {
                HStack(spacing:6) {
                    Circle().fill(ready ? Color(0x529C7A) : Color(0xC8CFCC)).frame(width:7,height:7)
                    Text(ready ? ai.prefs.current.model : tr("连接 AI 模型")).font(.system(size:12,weight:.medium)).lineLimit(1).truncationMode(.middle)
                    Image(systemName:"chevron.down").font(.system(size:9,weight:.semibold))
                }.foregroundStyle(ready ? Color(0x495954) : Color.pine).padding(.horizontal,10).frame(height:27)
                    .background(Color(0xEDF2EF),in:Capsule())
            }.buttonStyle(.plain).help(tr("模型设置  ⌘,"))
            Spacer()
            if !translating && !ai.messages.isEmpty {
                Glyph("square.and.pencil",tr("新对话"),size:14) { ai.clearChat() }
            }
            Glyph("slider.horizontal.3",tr("模型设置"),size:14) { ai.setting = true }
        }.padding(.horizontal,15).frame(height:48)
    }
    func shortcut(_ icon:String,_ title:String,_ text:String,_ scope:Scope) -> some View {
        Button {
            ai.scope = scope
            ai.ask(text,scope:scope,reader:r)
        } label: {
            HStack(spacing:11) {
                Image(systemName:icon).font(.system(size:14,weight:.medium)).frame(width:18).foregroundStyle(Color.pine)
                Text(title).font(.system(size:13,weight:.medium))
                Spacer()
                Image(systemName:"arrow.up.right").font(.system(size:11)).foregroundStyle(Color.muted)
            }.padding(.horizontal,13).frame(height:42).background(.white,in:RoundedRectangle(cornerRadius:10))
                .overlay(RoundedRectangle(cornerRadius:10).stroke(Color.divider.opacity(0.86)))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    var start: some View {
        VStack(alignment:.leading,spacing:0) {
            Spacer(minLength:8)
            Image(systemName:"sparkles").font(.system(size:23,weight:.medium)).foregroundStyle(Color.pine)
                .frame(width:46,height:46)
                .background(LinearGradient(colors:[Color(0xDCEDE4),Color(0xEEF4EE)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:14))
            Text(tr("一起读这篇文档")).font(.system(size:19,weight:.semibold)).padding(.top,16)
            Text(ready ? tr("从文档中查找依据，点击页码回到原文。") : tr("先连接模型，再提问或翻译选文。"))
                .font(.system(size:12.5)).lineSpacing(4).foregroundStyle(Color.muted).padding(.top,7)
            VStack(spacing:9) {
                shortcut("text.alignleft",tr("总结全文要点"),tr("概括这篇文档的核心问题、主要观点、证据和结论。请标明关键页码。"),.document)
                shortcut("doc.text.magnifyingglass",tr("解读第 \(r.page+1) 页","Explain page \(r.page+1)"),tr("请用容易理解的语言解释这一页的重点和推理过程。"),.page)
                if r.selectedText.isEmpty {
                    shortcut("function",tr("解释本页公式与符号"),tr("找出这一页的数学公式，逐一解释符号和直观含义。如果没有公式，请说明并概括关键术语。"),.page)
                } else {
                    shortcut("text.quote",tr("解释选中内容"),tr("解释选文的含义、术语和公式。"),.selection)
                }
            }.padding(.top,23)
            Spacer(minLength:10)
            Spacer(minLength:8)
        }.padding(.horizontal,20).frame(maxWidth:.infinity,alignment:.leading)
    }
    func send() { ai.ask(ai.draft,scope:ai.scope,reader:r) }
    var composer: some View {
        VStack(alignment:.leading,spacing:9) {
            TextField(tr("就这篇文档提问…"),text:$ai.draft,axis:.vertical)
                .lineLimit(2...6).focused($writing).textFieldStyle(.plain).font(.system(size:14)).onSubmit { send() }
                .padding(.horizontal,3)
            HStack {
                Menu {
                    ForEach(Scope.allCases,id:\.self) { s in
                        Button(s.label) { ai.scope = s; ai.status = "" }
                            .disabled(s == .selection && r.selectedText.isEmpty)
                    }
                } label: {
                    HStack(spacing:6) {
                        Image(systemName:ai.scope == .selection ? "text.quote" : "doc.text")
                        Text(ai.scope == .page ? pageLabel(r.page+1) : ai.scope.label)
                        Image(systemName:"chevron.down").font(.system(size:9))
                    }.font(.system(size:12))
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                Spacer()
                Button { if ai.asking { ai.stopChat() } else { send() } } label: {
                    Image(systemName:ai.asking ? "stop.fill" : "arrow.up")
                        .font(.system(size:ai.asking ? 11 : 15,weight:.semibold)).foregroundStyle(.white)
                        .frame(width:30,height:30).background(ai.asking || !ai.draft.clean.isEmpty ? Color.pine : Color(0xADC3BA),in:Circle())
                }.buttonStyle(.plain).disabled(!ai.asking && ai.draft.clean.isEmpty).help(ai.asking ? tr("停止生成") : tr("发送问题  ⌘↩"))
                .keyboardShortcut(.return,modifiers:.command)
            }
        }.padding(12).background(.white,in:RoundedRectangle(cornerRadius:15))
            .overlay(RoundedRectangle(cornerRadius:15).stroke(writing ? Color.pine.opacity(0.65) : Color(0xD8E0DC)))
            .shadow(color:.black.opacity(0.035),radius:4,y:2).padding(.horizontal,14).padding(.top,6)
    }
    var translateArea: some View {
        VStack(spacing:0) {
            HStack {
                Text(tr("自动检测")).font(.system(size:13)).foregroundStyle(Color.muted)
                Spacer()
                Image(systemName:"arrow.right").font(.system(size:12)).foregroundStyle(Color.muted)
                Spacer()
                Menu {
                    ForEach(Assistant.languages,id:\.self) { lang in
                        Button(lang) { ai.change{$0.language = lang}; ai.stopTranslation(); ai.result = nil }
                    }
                } label: { Text(ai.prefs.language).fontWeight(.medium) }
                    .menuStyle(.borderlessButton).fixedSize()
            }.padding(.horizontal,16).frame(height:41).background(Color(0xF0F4F1),in:RoundedRectangle(cornerRadius:10))
                .padding(.horizontal,16).padding(.vertical,6)
            TranslationAction(reader:r,job:r.translation)
            if let result = ai.result {
                Typeset(reader:r,rows:[result],translation:true).id(result.id)
            } else {
                VStack(spacing:14) {
                    Spacer()
                    Image(systemName:"character.bubble").font(.system(size:30,weight:.light)).foregroundStyle(Color.pine)
                    Text(tr("选中文字，一键翻译")).font(.headline)
                    Text(tr("拖选 PDF 中的段落，点击浮动工具栏里的「译」。也可以开启下方的自动翻译。"))
                        .lineSpacing(5).multilineTextAlignment(.center).foregroundStyle(Color.muted).font(.system(size:13))
                        .fixedSize(horizontal:false,vertical:true)
                    if !r.selectedText.isEmpty || !ai.source.isEmpty {
                        Text(r.selectedText.isEmpty ? ai.source : r.selectedText).lineLimit(4).font(.system(size:12)).foregroundStyle(Color.muted)
                            .padding(12).background(Color.fog,in:RoundedRectangle(cornerRadius:10))
                    }
                    Spacer()
                }.padding(.horizontal,25)
            }
            VStack(alignment:.leading,spacing:11) {
                Toggle(isOn:Binding(get:{ai.prefs.auto},set:{ on in
                    if on && !ready { ai.setting = true; return }
                    if !on { ai.cancelScheduled() }
                    ai.change{$0.auto = on}
                })) { Text(tr("选中后自动翻译")).fontWeight(.medium).frame(maxWidth:.infinity,alignment:.leading) }
                    .toggleStyle(.switch).controlSize(.small)
                Text(ai.prefs.auto ? tr("选文将自动发送至 \(ai.prefs.selected.label)，按模型用量计费。","Selected text goes to \(ai.prefs.selected.label). Usage charges may apply.") : tr("关闭后需手动翻译选文。全文翻译单独启动。","Selection translation is manual. Full translation starts separately."))
                    .font(.system(size:11.5)).lineSpacing(3).foregroundStyle(Color.muted)
                Button {
                    if ai.translating { ai.stopTranslation() }
                    else if !r.selectedText.isEmpty { r.translateSelection() }
                    else if !ai.source.isEmpty { ai.translate(ai.source,page:ai.sourcePage) }
                    else { ai.setting = true }
                } label: {
                    Text(ai.translating ? tr("停止翻译") : !ready ? tr("设置翻译模型") : ai.source.isEmpty || (!r.selectedText.isEmpty && ai.source != r.selectedText) ? tr("翻译选文") : tr("重新翻译"))
                        .fontWeight(.medium).foregroundStyle(.white).frame(maxWidth:.infinity).frame(height:35)
                        .background(Color.pine,in:RoundedRectangle(cornerRadius:9))
                }.buttonStyle(.plain).disabled(ready && ai.source.isEmpty && r.selectedText.isEmpty && !ai.translating)
            }.padding(17)
        }
    }
    var body: some View {
        VStack(spacing:0) {
            toolbar
            if !ai.status.isEmpty {
                Text(ai.status).font(.system(size:12)).foregroundStyle(Color(0xA65331)).padding(.horizontal,15).padding(.vertical,5)
            }
            if translating { translateArea }
            else {
                if ai.messages.isEmpty { start }
                else { Typeset(reader:r,rows:ai.messages,translation:false) }
                composer
                Text(tr("发送所选范围和最近对话 · 请核对原文")).font(.system(size:11)).foregroundStyle(Color.muted)
                    .padding(.top,10).padding(.bottom,13)
            }
        }
        .onChange(of:r.selectedText) { _,text in
            if text.isEmpty && ai.scope == .selection { ai.scope = .page }
            else if !text.isEmpty { ai.scope = .selection }
        }
    }
}
