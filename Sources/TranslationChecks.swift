#if CHECK
import AppKit
import PDFKit
import SwiftUI

@MainActor func checkTranslation(_ a:AppDelegate,_ tmp:URL,cachedOnly:Bool) async {
    let r = a.reader!, job = r.translation
    var failures = 0
    func check(_ yes:Bool,_ label:String) {
        print(yes ? "PASS" : "FAIL",label);fflush(stdout)
        if !yes {failures += 1}
    }
    func sleep(_ ms:UInt64 = 200) async {try? await Task.sleep(nanoseconds:ms*1_000_000)}
    func wait(_ tries:Int = 500, _ condition:()->Bool) async {
        for _ in 0..<tries {
            if condition() {return}
            await sleep(100)
        }
        check(false,"timeout")
    }
    func snapView(_ view:NSView?,_ label:String) {
        guard ProcessInfo.processInfo.environment["PAPER_SNAP"] == "1",let v=view,
            let b=v.bitmapImageRepForCachingDisplay(in:v.bounds) else {return}
        v.cacheDisplay(in:v.bounds,to:b)
        try? b.representation(using:.png,properties:[:])?.write(to:tmp.appendingPathComponent(label+".png"))
    }
    func findPDF(_ v:NSView)->PDFView? {
        if let pdf = v as? PDFView {return pdf}
        for sub in v.subviews {if let result=findPDF(sub) {return result}}
        return nil
    }
    defer {
        if let sheet=a.window.attachedSheet {a.window.endSheet(sheet)}
        try? String(failures).write(to:tmp.appendingPathComponent("failures"),atomically:true,encoding:.utf8)
        NSApp.terminate(nil)
    }
    guard let id = r.activeID else {check(false,"test document");return}
    do {
        if !cachedOnly {
            guard let port=ProcessInfo.processInfo.environment["FIXTURE_PORT"],Int(port) != nil else {check(false,"port");return}
            var fixture=Profile(.custom)
            fixture.host="http://127.0.0.1:\(port)/v1"
            fixture.model="fixture"
            try r.assistant.configure(fixture,key:"",erase:false)
        }
        r.resume(id); r.showPanel(.translation)
        await sleep(750)
        snapView(a.window.contentView,"reader")
        job.show(r)
        await wait{!job.checking}
        await sleep(480)
        check(a.window.attachedSheet != nil,"translation sheet opens")
        snapView(a.window.attachedSheet?.contentView,"sheet")
        await wait{!job.setup.checking}
        if ProcessInfo.processInfo.environment["RPDF_TEST_CLEAN_TEX"] == "1" && !cachedOnly {
            check(!job.setup.ready && !job.setup.installing && TranslationExport.compiler == nil,"first use needs consent")
            job.setup.deferred = true
            check(!job.setup.working,"defer installation")
            let damaged = tmp.appendingPathComponent("corrupt.tar.xz")
            try Data("incorrect".utf8).write(to:damaged)
            if let part = TypesetterInstaller.manifest?.parts.first {
                check((try? TypesetterInstaller.verify(damaged,part)) == nil,"reject damaged archive")
            }
            job.setup.install()
            job.setup.cancel()
            await wait{!job.setup.working}
            check(TypesetterInstaller.installed == nil && job.setup.failure.isEmpty,"cancel leaves no partial installation")
            job.setup.install()
            await sleep(650)
            snapView(a.window.attachedSheet?.contentView,"install")
            await wait(7200){!job.setup.working}
            check(job.completed == 0 && !job.busy && TypesetterInstaller.installed != nil,"installation separate from API use")
            print("install",job.setup.failure)
        }
        check(job.setup.ready && !job.setup.working,"XeLaTeX ready")
        guard job.setup.ready else {return}
        if !cachedOnly {
            check(ReadingTeX.math(#"\input{file}"#) == nil && ReadingTeX.math("a^^41") == nil,"untrusted commands rejected")
            check(ReadingTeX.math(#"\frac{a}{b}"#) != nil,"fraction accepted")
            job.mode = .vision
            await sleep(500)
            await wait{!job.checking}
            job.start(r)
            await wait{job.completed > 0 || !job.busy}
            job.stop()
            await wait{!job.busy}
            check(job.completed>0 && job.completed<job.total,"pause preserves partial progress")
            job.inspect(r); await wait{!job.checking}
            check(job.completed>0 && !job.hasCache,"cache detected after pause")
            job.start(r)
            await wait{!job.busy}
            print("result",job.status)
            check(job.edition?.figures == job.total && job.edition?.equations == job.total,"image and equation roundtrip")
            if let folder = job.folder {
                let first = TranslationEngine.cached(folder,1)
                check(first?.blocks.contains(where:{$0.text.contains("连续译文")}) == true,"translated text stored")
                let attr = try FileManager.default.attributesOfItem(atPath:TranslationEngine.path(folder,1).path)
                job.start(r)
                await wait{!job.busy}
                let after = try FileManager.default.attributesOfItem(atPath:TranslationEngine.path(folder,1).path)
                check(attr[.modificationDate] as? Date == after[.modificationDate] as? Date,"recompile does not overwrite page cache")
            }
        }
        check(job.hasCache && job.edition?.starts.count == r.pdf?.pageCount,"aligned page map restored")
        guard let output = job.output,let edition=job.edition else {check(false,"edition missing");return}
        for file in ["Translation.pdf","Parallel.pdf"] {
            check(PDFDocument(url:output.appendingPathComponent(file))?.pageCount == edition.total,file)
        }
        await sleep(250)
        snapView(a.window.attachedSheet?.contentView,"ready")
        job.preview(parallel:true)
        await sleep(1300)
        let win = NSApp.windows.first{ $0.isVisible && $0 !== a.window && $0.contentView.flatMap(findPDF) != nil }
        check(win?.contentView.flatMap(findPDF)?.document?.pageCount == edition.total,"in-app bilingual viewer")
        snapView(win?.contentView,"preview")
        if let win,ProcessInfo.processInfo.environment["PAPER_SNAP"] == "1" {
            try? String(win.windowNumber).write(to:tmp.appendingPathComponent("window-number"),atomically:true,encoding:.utf8)
            await sleep(2200)
        }
        win?.close()
    }catch { check(false,error.localizedDescription) }
}
#endif
