#if CHECK
import AppKit
import WebKit
import PDFKit
func runAI(_ a:AppDelegate,_ dir:URL) {
    let reader = a.reader!, ai = reader.assistant
    let window = a.window!
    var failures = 0
    func expect(_ ok:Bool,_ name:String) { if !ok {failures += 1}; print(ok ? "PASS" : "FAIL",name); fflush(stdout) }
    func pause(_ n:Double) async { try? await Task.sleep(nanoseconds:UInt64(n*1e9)) }
    func wheel(_ pixels:Int32) {
        guard let cg = CGEvent(scrollWheelEvent2Source:nil,units:.pixel,wheelCount:1,wheel1:pixels,wheel2:0,wheel3:0),
              let event = NSEvent(cgEvent:cg),
              let scroll = reader.view.documentView?.enclosingScrollView else { return }
        scroll.scrollWheel(with:event)
    }
    func web(_ view:NSView) -> WKWebView? {
        if let v = view as? WKWebView { return v }
        for sub in view.subviews { if let child = web(sub) { return child } }
        return nil
    }
    func click(_ point:NSPoint) {
        for k in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
            if let e = NSEvent.mouseEvent(with:k,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1) {
                NSApp.postEvent(e,atStart:false)
            }
        }
    }
    Task { @MainActor in
        do {
            let port = ProcessInfo.processInfo.environment["FIXTURE_PORT"]!
            expect(reader.home && !ai.prefs.auto && !ai.prefs.configured,"home, no initial network or auto-translate")
            await pause(0.6)
            snap(a,dir,"home")
            ai.setting = true
            await pause(0.5)
            expect(window.attachedSheet != nil,"model settings opens on home")
            snap(a,dir,"settings")
            ai.setting = false
            await pause(0.45)
            reader.resume(reader.activeID!)
            let doc = reader.pdf!
            let originalID = reader.activeID!
            for v in Vendor.allCases where v != .custom {
                let c = try Profile(v).validated("temporary-test")
                let req = try c.request([["role":"user","content":"hello"]])
                expect(req.url?.absoluteString == v.endpoint+"/chat/completions" && req.value(forHTTPHeaderField:"Authorization")=="Bearer temporary-test",v.rawValue+" local request validation")
            }
            for v in Vendor.allCases {
                var profile = Profile(v)
                if v == .custom { profile.host = "http://127.0.0.1:\(port)"; profile.model = "fixture" }
                for model in v == .deepseek ? v.models : [profile.model] {
                    profile.model = model
                    let client = try profile.validated("temporary-test")
                    let chat = try JSONSerialization.jsonObject(with:client.request([]).httpBody!) as! [String:Any]
                    let quick = try JSONSerialization.jsonObject(with:client.request([],selection:true).httpBody!) as! [String:Any]
                    let direct = (quick["thinking"] as? [String:String])?["type"] == "disabled"
                    expect(chat["thinking"] == nil && (v == .deepseek ? direct : quick["thinking"] == nil) && quick["stream"] as? Bool == true, "fast selection mode scoped to supported DeepSeek models · "+model)
                }
            }
            var p = Profile(.custom)
            p.model = "fixture"
            p.host = "http://external.invalid/v1"
            expect((try? p.destination())==nil,"reject remote HTTP")
            p.host = "http://127.0.0.1:\(port)/v1/"
            let full = try p.destination()
            p.host = full.absoluteString
            expect((try? p.destination())==full,"accept base URL or full URL")
            let dummy = UUID().uuidString
            try ai.configure(p,key:dummy,erase:false)
            defer { try? Secret.set("",for:p) }
            let secrets = try String(contentsOf:ai.file)
            let checkSecret = try ai.connection(ai.prefs.current)
            expect(!secrets.contains(dummy) && checkSecret.key == dummy,"keychain round trip, no key in JSON")
            try ai.configure(p,key:"",erase:true)
            expect(!ai.prefs.current.hasKey,"remove synthetic API key")
            try ai.configure(p,key:"",erase:false)
            var plain = p
            plain.stream = false
            let json = try await plain.validated("").run([["role":"user","content":"text"]]){_ in}
            expect(json=="JSON OK","non-streaming completion")
            do {
                _ = try await plain.validated("").run([["role":"user","content":"deny"]]){_ in}
                expect(false,"authentication error")
            } catch { expect(error.localizedDescription.contains("401"),"authentication error") }
            let huge = (0...99).map { ($0,String(repeating:"sample ",count:220)) }
            let short = try Evidence.gather(huge,query:"test",page:3)
            expect(short.label.contains("长文节选") && short.text.count<69000,"long document context bound")
            ai.ask("用一个简单的公式说明文中的时间与速度。",scope:.document,reader:reader)
            await pause(1.6)
            print("channel",ai.status,ai.messages.last?.failure ?? "no message")
            expect(ai.messages.last?.complete==true && ai.messages.last?.output.contains("叶子")==true,"full board: PDF extraction and streaming")
            snap(a,dir,"math")
            if let view = web(window.contentView!) {
                // A new WebKit content process can still be loading after the stream has ended.
                for _ in 0..<80 {
                    if (try? await view.evaluateJavaScript("typeof markdown === 'function' && !!document.querySelector('.katex-display')") as? Bool) == true { break }
                    await pause(0.10)
                }
                let motion = try await view.evaluateJavaScript(#"""
                (() => {
                    const box = document.createElement("section");
                    const put = (output,pending=true,failure="") =>
                        window.renderReply(box,{id:"check",output,pending,failure},markdown);
                    document.body.appendChild(box);
                    try {
                        put("");
                        put("你好🌊");
                        const flowing = !document.hidden && !matchMedia("(prefers-reduced-motion: reduce)").matches;
                        const animated = box.getAnimations({subtree:true}).length;
                        const first = box.firstChild;
                        put("你好🌊 \\(x^");
                        const held = !box.textContent.includes("x^");
                        put("你好🌊 \\(x^2\\) [第 2 页]",false);
                        const stable = !flowing || (animated > 1 && first === box.firstChild);
                        const math = !!box.querySelector(".katex") && !box.querySelector(".katex [data-rpdf-run]");
                        window.renderReply(box,{id:"cached",output:"已缓存",pending:false},markdown);
                        return [stable,held,math,box.textContent.trim()==="已缓存" && !box.getAnimations({subtree:true}).length];
                    } finally { window.clearReply(box); box.remove(); }
                })()
                """#) as? [Bool]
                expect(motion == [true,true,true,true],"streaming text, complete formulas and instant cached answers")
                let count = try await view.evaluateJavaScript("document.querySelectorAll('.katex').length") as? Int
                let display = try await view.evaluateJavaScript("document.querySelectorAll('.katex-display').length") as? Int
                let table = try await view.evaluateJavaScript("document.querySelectorAll('table').length") as? Int
                print("web elements",count ?? 0,display ?? 0,table ?? 0)
                expect((count ?? 0)>=5 && display==1 && table==1,"inline and display TeX and Markdown tables")
                let safe = try await view.evaluateJavaScript(#"markdown('<img src=x onerror=alert(1)>![link](https://bad.invalid)').indexOf('<img')===-1"#) as? Bool
                expect(safe==true,"no remote images or HTML from model")
                _ = try await view.evaluateJavaScript("document.querySelector('[data-page=\"2\"]')?.click(); true")
                await pause(0.35)
                expect(reader.page==1,"citation navigation")
            } else { expect(false,"web renderer loaded") }
            reader.go(0)
            ai.ask("当前页测试",scope:.page,reader:reader)
            await pause(0.45)
            expect(ai.messages.last?.output=="PAGE OK","current page scope")
            let select = doc.findString("鞋底沾满了松针",withOptions:[]).first!
            reader.view.currentSelection = reader.pdf?.findString("鞋底沾满了松针",withOptions:[]).first
            await pause(0.65)
            expect(reader.palette != nil && ai.result==nil,"manual translation default")
            snap(a,dir,"selection")
            let originalBar = reader.palette
            wheel(-72)
            await pause(0.3)
            expect(reader.palette != nil && reader.palette != originalBar && ai.result==nil,"wheel follows toolbar without triggering translation")
            wheel(72)
            await pause(0.3)
            ai.ask("选文测试",scope:.selection,reader:reader)
            await pause(0.4)
            expect(ai.messages.last?.output=="SELECTION OK","selection-only scope")
            ai.change{$0.language = "English"}
            if let pos = reader.palette {
                click(reader.view.convert(NSPoint(x:pos.x+28,y:reader.view.bounds.height-pos.y),to:nil))
            }
            await pause(0.85)
            expect(reader.panel == .translation && ai.result?.output.contains("Pine needles")==true,"toolbar translates only selection")
            snap(a,dir,"translation")
            ai.change{$0.auto = true}
            reader.showPanel(.notes)
            reader.view.currentSelection = doc.findString("半山有一座只剩下石基的亭子",withOptions:[]).first
            await pause(0.25)
            wheel(-45)
            await pause(1.35)
            expect(ai.result?.output.contains("pavilion")==true,"auto translate after selection")
            expect(reader.inline != nil && reader.panel == .notes,"keep right panel when translating inline")
            snap(a,dir,"inline")
            if let layout = reader.inline?.layout {
                expect(layout.card.minY>layout.selected.maxY && layout.toolbar.maxY<layout.selected.minY,"toolbar and translation clear source")
                print("Overlay:",layout)
                let token = reader.inline?.id, response = ai.result?.id
                wheel(-140)
                await pause(0.35)
                expect(reader.inline?.id==token && ai.result?.id==response && reader.palette != nil,"wheel retains translator, toolbar and API response")
                if let moved = reader.inline?.layout {
                    expect(moved.selected.minY < layout.selected.minY-10 && moved.toolbar.minY < layout.toolbar.minY-10 && moved.card.minY < layout.card.minY-10,"both overlays move with selected text")
                    expect(!moved.card.intersects(moved.selected) && !moved.toolbar.intersects(moved.selected),"wheel avoids selected lines")
                }
                snap(a,dir,"scrolled")
                wheel(-680)
                await pause(0.3)
                expect(reader.inline?.id==token && reader.inline?.layout.selected.minY==0 && ai.result?.id==response,"keep overlays at edge when selection leaves viewport")
                wheel(900)
                await pause(0.35)
                expect(reader.inline?.id==token && ai.result?.id==response && (reader.inline?.layout.selected.minY ?? 0)>300,"wheel back restores anchored translation")
                snap(a,dir,"returned")
            }
            reader.expandTranslation()
            expect(reader.inline==nil && reader.panel == .translation && ai.result?.complete==true,"expand without a second request")
            ai.change{$0.auto = false}
            reader.view.currentSelection = reader.pdf?.findString("鞋底沾满了松针",withOptions:[]).first
            await pause(0.8)
            expect(ai.result?.output.contains("pavilion")==true,"auto-translate can be turned off")
            reader.clearSelection()
            let sizes = [CGSize(width:420,height:565),CGSize(width:720,height:805),CGSize(width:1300,height:920)]
            var valid = true
            for size in sizes {
                for x in [-80.0, 22.0, size.width-78] {
                    for y in [0.0,32.0,size.height/2,size.height-76] {
                        let box = CGRect(x:x,y:y,width:300,height:76)
                        let viewport = CGRect(origin:.zero,size:size)
                        if let l = TranslationLayout.place(source:box,viewport:size,characters:650) {
                            valid = valid && viewport.contains(l.card) && viewport.contains(l.toolbar) && viewport.contains(l.selected)
                            valid = valid && l.selected == box.intersection(viewport).integral
                            valid = valid && !l.card.intersects(l.selected) && !l.toolbar.intersects(l.selected) && !l.card.intersects(l.toolbar)
                        } else { valid = false }
                    }
                }
            }
            expect(valid,"36 clipping, top and bottom-edge cases")
            let fullRect = CGRect(origin:.zero,size:sizes[0])
            expect(TranslationLayout.place(source:fullRect,viewport:sizes[0],characters:50)==nil,"avoid overlay for full-height selection")
            reader.panel = .notes
            ai.change{$0.auto = true}
            let first = doc.page(at:0)!
            reader.view.currentSelection = doc.selection(from:first,at:NSPoint(x:55,y:418),to:first,at:NSPoint(x:260,y:371))
            await pause(1.5)
            expect(reader.inline != nil && ai.result?.complete==true,"multi-line inline translation")
            snap(a,dir,"paragraph")
            reader.clearSelection()
            reader.shelf.right = false
            await pause(0.55)
            reader.go(0)
            reader.view.currentSelection = doc.findString("半山有一座只剩下石基的亭子",withOptions:[]).first
            await pause(1.4)
            expect(reader.inline != nil && !reader.shelf.right,"closed sidebar stays closed")
            if let layout = reader.inline?.layout {
                expect(layout.card.maxY < layout.selected.minY,"bottom-edge selection stays in place with card above")
            }
            snap(a,dir,"low")
            reader.go(1)
            await pause(0.4)
            expect(reader.inline == nil && reader.palette == nil,"navigation dismisses the translation")
            reader.clearSelection()
            reader.shelf.right = true
            await pause(0.4)
            reader.go(0)
            reader.view.currentSelection = reader.pdf?.findString("鞋底沾满了松针",withOptions:[]).first
            // Clearing before a selection settles must suppress both cached and remote results.
            reader.clearSelection()
            await pause(0.3)
            expect(reader.inline == nil && ai.source != select.string,"cancel pending automatic translation")
            let delayed = doc.findString("沿着其中一条细线",withOptions:[]).first!
            let previous = ai.result?.id
            reader.view.currentSelection = delayed
            for _ in 0..<100 {
                if ai.result?.id != previous && ai.translating && ai.result?.output.isEmpty == false { break }
                await pause(0.01)
            }
            expect(ai.result?.prompt == delayed.string && ai.translating && ai.result?.output.isEmpty == false,"first translation fragment arrives before stream ends")
            let fastView = web(window.contentView!)
            let second = doc.findString("半山有一座只剩下石基的亭子",withOptions:[]).first!
            reader.view.currentSelection = second
            await pause(0.85)
            expect(ai.result?.prompt == second.string && ai.result?.complete == true && ai.result?.output.contains("pavilion")==true,"a cancelled response cannot overwrite a newer selection")
            expect(fastView != nil && web(window.contentView!) === fastView, "reuse inline typesetter")
            reader.clearSelection()
            ai.translate(delayed.string!,page:0,automatic:true)
            expect(ai.translating,"cancelled translation is not cached")
            ai.stopTranslation()
            ai.translate(select.string!,page:1,automatic:true)
            expect(ai.result?.complete == true && !ai.translating && ai.sourcePage == 1 && ai.result?.output.contains("Pine needles")==true,"memory hit restores translation with current page")
            ai.translate(select.string!,page:1)
            expect(ai.translating,"explicit retranslation bypasses cache")
            ai.stopTranslation()
            ai.change { $0.language = "简体中文" }
            ai.translate(select.string!,page:0,automatic:true)
            expect(ai.translating,"target language isolates cache")
            ai.stopTranslation()
            ai.change { $0.language = "English" }
            ai.change{$0.auto = false}
            reader.showPanel(.ask)
            ai.ask("暂停测试",scope:.page,reader:reader)
            await pause(0.35); ai.stopChat()
            let stop = ai.messages.last?.output
            await pause(0.5)
            expect(!ai.asking && ai.messages.last?.output == stop && !(stop ?? "").isEmpty,"cancel partial stream")
            reader.open(reader.shelf.books[1].id)
            expect(ai.messages.isEmpty && ai.result==nil,"isolate conversations per document")
            ai.translate(select.string!,page:0,automatic:true)
            expect(ai.translating,"switching documents clears translation memory")
            ai.stopTranslation()
            reader.open(originalID)
            expect(ai.messages.count==4,"recover session when switching back")
            ai.clearChat()
            expect((try? String(contentsOf:ai.file))?.contains("Pine needles")==false,"document text stays out of settings")
            reader.accept([Bundle.main.url(forResource:"Shore",withExtension:"pdf")!])
            await pause(0.7)
            ai.change { $0.language = "简体中文"; $0.auto = true }
            reader.panel = .notes
            reader.shelf.right = false
            reader.zoom(1.54)
            await pause(0.5)
            reader.go(0)
            if let page = reader.pdf?.page(at:0), let text = page.string as NSString? {
                let from = text.range(of:"For a fixed change")
                let to = text.range(of:"vertical rise of the water.")
                if from.location != NSNotFound && to.location != NSNotFound {
                    reader.view.currentSelection = page.selection(for:NSRange(location:from.location,length:NSMaxRange(to)-from.location))
                }
            }
            await pause(1.35)
            expect(reader.inline != nil && ai.result?.output.hasPrefix("当水位")==true,"dense two-column English to Chinese")
            snap(a,dir,"columns")
            if let layout = reader.inline?.layout {
                let point = reader.view.convert(NSPoint(x:layout.card.maxX-24,y:reader.view.bounds.height-layout.card.minY-18),to:nil)
                click(point)
            }
            await pause(0.4)
            expect(reader.inline == nil && reader.selection == nil,"dismiss inline translation with close button")
            reader.showPanel(.notes)
            await pause(0.4)
            reader.open(originalID)
            await pause(0.45)
            reader.view.currentSelection = reader.pdf?.findString("鞋底沾满了松针",withOptions:[]).first
            await pause(0.15)
            reader.view.currentSelection = reader.pdf?.findString("半山有一座只剩下石基的亭子",withOptions:[]).first
            await pause(1.1)
            expect(reader.inline?.phrase=="半山有一座只剩下石基的亭子" && ai.result?.output.contains("pavilion")==true,"newest selection wins")
            reader.clearSelection()
            var changed = p
            changed.model = "different-model"
            try ai.configure(changed,key:"",erase:false)
            ai.translate("半山有一座只剩下石基的亭子",page:0,automatic:true)
            expect(ai.translating && !ai.prefs.auto,"changing model clears translation memory and disables automatic requests")
            ai.stopTranslation()
            ai.change { $0.auto = false }
        } catch { print(error); expect(false,"unexpected error") }
        print("AI failures",failures)
        try! String(failures).write(to:dir.appendingPathComponent("failures"),atomically:true,encoding:.utf8)
        NSApp.terminate(nil)
    }
}
#endif
