import Foundation
import PDFKit

struct TranslationEdition: Codable {
    var starts: [Int]
    var review: [Int]
    var figures: Int
    var equations: Int
    var total: Int
    static func load(_ folder:URL) -> Self? {
        guard let data = try? Data(contentsOf:folder.appendingPathComponent("edition.json")),
              let value = try? JSONDecoder().decode(Self.self,from:data),
              !value.starts.isEmpty, value.total > 0,
              ["Translation.pdf","Parallel.pdf","Translation.tex"].allSatisfy({ FileManager.default.fileExists(atPath:folder.appendingPathComponent($0).path) }) else { return nil }
        return value
    }
}

enum TranslationExport {
    static var compiler: URL? {
        if let managed = TypesetterInstaller.installed { return managed }
        #if CHECK
        if ProcessInfo.processInfo.environment["RPDF_TEST_CLEAN_TEX"] == "1" { return nil }
        #endif
        return ["/Library/TeX/texbin/xelatex","/opt/homebrew/bin/xelatex","/usr/local/bin/xelatex"]
            .map{URL(fileURLWithPath:$0)}.first{FileManager.default.isExecutableFile(atPath:$0.path)}
    }
    static func compile(_ path:URL) throws -> String {
        guard let executable = compiler else { throw AIError(tr("译文已保留。安装排版组件后点「仅重新排版」即可。","Text saved. Install the typesetter, then select Rebuild locally.")) }
        return try compile(path,using:executable,managedRoot:executable == TypesetterInstaller.installed ? executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() : nil)
    }
    static func compile(_ path:URL, using executable:URL, managedRoot:URL?) throws -> String {
        let profile = #"""
        (version 1)
        (allow default)
        (deny network*)
        (deny file-write*)
        (deny file-read-data (subpath "/Users") (subpath "/Volumes"))
        (allow file-read-data (subpath (param "TEXROOT")))
        (allow file-read-data file-read* file-write* (subpath (param "JOB")))
        (allow file-write* (literal "/dev/null"))
        """#
        // Foundation shortens /private/var to /var; sandbox profiles require the physical path.
        guard let physical = realpath(path.path,nil) else { throw AIError("Invalid output directory") }
        defer { free(physical) }
        let root = String(cString:physical)
        let bin=executable.deletingLastPathComponent()
        let texRoot=managedRoot ?? path
        guard let runtimePath=realpath(texRoot.path,nil) else {throw AIError("Invalid TeX directory")}
        defer{free(runtimePath)}
        let runtime=String(cString:runtimePath)
        let env=["PWD":root,"HOME":root,"TMPDIR":root,"PATH":bin.path+":/usr/bin:/bin",
                 "openin_any":"p","openout_any":"p","LANG":"en_US.UTF-8",
                 "TEXMFVAR":root+"/var","TEXMFCONFIG":root+"/config","TEXMFHOME":managedRoot == nil ? root+"/texmf" : runtime+"/addons"]
        var commands=[(executable,["-no-shell-escape","-interaction=nonstopmode","-file-line-error","-halt-on-error"])]
        if managedRoot != nil {
            // Keep paths with spaces out of XeTeX's command-string driver interface.
            commands[0].1.append("-no-pdf")
            commands.append((bin.appendingPathComponent("xdvipdfmx"),["-q","-E","-o","Translation.pdf","Translation.xdv"]))
        }
        commands[0].1.append("Translation.tex")
        let log = path.appendingPathComponent("compiler.txt")
        try Data().write(to:log)
        let sink = try FileHandle(forWritingTo:log)
        defer {try? sink.close()}
        for (tool,arguments) in commands {
            let proc=Process()
            proc.executableURL=URL(fileURLWithPath:"/usr/bin/sandbox-exec")
            proc.arguments=["-D","JOB="+root,"-D","TEXROOT="+runtime,"-p",profile,tool.path]+arguments
            proc.currentDirectoryURL=path
            proc.environment=env
            proc.standardInput = FileHandle.nullDevice
            proc.standardOutput = sink; proc.standardError = sink
            try proc.run()
            let deadline = Date().addingTimeInterval(180)
            while proc.isRunning {
                if Task.isCancelled || Date() > deadline {
                    proc.terminate()
                    try Task.checkCancellation()
                    throw AIError(tr("编译超时，已保留译文。","Typesetting timed out. Translation saved."))
                }
                Thread.sleep(forTimeInterval:0.12)
            }
            guard proc.terminationStatus == 0 else {
                throw AIError(tr("XeLaTeX 编译失败。请检查字体或重新安装排版组件。","XeLaTeX failed. Check fonts or reinstall the typesetter."))
            }
        }
        return String(decoding:try Data(contentsOf:log),as:UTF8.self)
    }

    static func export(source:URL, pages:[TranslatedPage], language:String, into folder:URL) throws -> TranslationEdition {
        let fm = FileManager.default
        guard let original = PDFDocument(url:source), !original.isLocked, pages.count == original.pageCount,
              !pages.isEmpty, pages.enumerated().allSatisfy({ $1.number == $0+1 }) else {
            throw AIError(tr("页码不连续，尚不能导出全文。","Some pages are missing. Resume translation first."))
        }
        try fm.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let work = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("typeset-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:work,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:work) }
        let assets = work.appendingPathComponent("figures")
        try fm.createDirectory(at:assets,withIntermediateDirectories:false)
        var review = Set(pages.filter{ $0.unresolved(language) }.map(\.number))
        var figures = 0, equations = 0
        var crops = [String:String]()
        var consolidated = Set<Int>()
        for p in pages {
            try Task.checkCancellation()
            guard let page = original.page(at:p.number-1) else { throw AIError("PDF \(p.number)") }
            let pictures = p.blocks.indices.filter { p.blocks[$0].kind == "figure" }
            let caption = p.blocks.firstIndex { $0.kind == "caption" } ?? p.blocks.count
            let canGroup = !pictures.isEmpty && pictures.allSatisfy{ $0 < caption } && (pictures.count == 1 || p.blocks.filter{ $0.kind == "caption" }.count <= 1)
            let anchor = canGroup ? FigureLayout.anchoredPlate(page) : nil
            if anchor != nil { consolidated.insert(p.number) }
            if anchor != nil && !p.blocks.contains(where:{$0.kind == "uncertain" || $0.requiresTranslation(language)}) {
                review.remove(p.number)
            }
            if page.annotations.contains(where: { $0.type == "Widget" }) ||
                p.blocks.contains(where:{ $0.text.contains("☒") || $0.text.contains("☐") || $0.text.lowercased().contains("n/a ") }) {
                review.insert(p.number)
            }
            for (i,b) in p.blocks.enumerated() where b.kind == "figure" {
                if anchor != nil && i != pictures.first { continue }
                try autoreleasepool {
                    let id = "\(p.number)-\(i)"
                    let path = "figures/plate-\(id).png"
                    guard let region = anchor ?? b.region else { review.insert(p.number); return }
                    if anchor == nil { review.insert(p.number) }
                    try FigureLayout.crop(page:page,region:region,to:work.appendingPathComponent(path))
                    crops[id] = path; figures += 1
                }
            }
        }

        let preamble = try ReadingTeX.preamble(language:language)
        var plain = ""
        func assemble(_ math:Bool) -> String {
            var lines = [preamble]
            equations = 0; plain = ""
            for page in pages {
                lines.append("\\Source{\(page.number)}")
                plain += "\n\n[ \(page.number) ]\n\n"
                let fit = page.length < 6500 && page.blocks.count < 120 && page.blocks.filter { $0.kind == "figure" }.count <= 5
                if fit { lines.append("\\BeginFit") }
                for (i,b) in page.blocks.enumerated() {
                    let s = b.text.clean
                    let joined = consolidated.contains(page.number)
                    if joined && b.kind == "figure" && crops["\(page.number)-\(i)"] == nil { continue }
                    if joined && s.count == 1 && s.first?.isASCII == true && s.first?.isLetter == true &&
                        page.blocks.prefix(i).contains(where: {$0.kind == "figure"}) && page.blocks.dropFirst(i).contains(where: {$0.kind == "caption"}) { continue }
                    if joined && b.kind == "heading" && ["文章", "论文", "Article"].contains(s) {continue}
                    if (b.kind == "metadata" || b.kind == "reference") &&
                        (["nature methods","自然方法","article","文章","论文类型","check for updates","检查更新"].contains(s.lowercased()) ||
                          (page.number>1 && s.count<78 && s.contains("doi.org/"))) { continue }
                    if b.kind == "figure", let path = crops["\(page.number)-\(i)"] {
                        lines.append("\\RImage{"+path+"}")
                        plain += "[\(path)]\n\n"
                        continue
                    }
                    if b.kind == "equation" {
                        if math,let equation = ReadingTeX.equation(s) {
                            equations += 1
                            lines.append(equation); plain += s+"\n\n"
                            continue
                        }
                        review.insert(page.number)
                    }
                    let cmd = ["title":"RTitle","heading":"RHead","caption":"RCaption","reference":"RRef","metadata":"RMeta","uncertain":"RCaption","figure":"RCaption"][b.kind] ?? "RBody"
                    let fallback = tr("请核对原页插图。","Check figure in the source PDF.")
                    let value = b.kind == "figure" && s.isEmpty ? fallback : s
                    let prose = ReadingTeX.prose(value,formulas:math)
                    lines.append("\\\(cmd){\(prose)}")
                    plain += value + "\n\n"
                }
                if fit { lines.append("\\EndFit") }
            }
            lines.append("\\end{document}")
            return lines.joined(separator:"\n")
        }
        let tex = work.appendingPathComponent("Translation.tex")
        try assemble(true).write(to:tex,atomically:true,encoding:.utf8)
        let flat = folder.appendingPathComponent("Translation.txt")
        try plain.write(to:flat,atomically:true,encoding:.utf8)
        var log:String
        do {
            do { log = try compile(work) }
            catch {
                try Task.checkCancellation()
                guard compiler != nil, equations > 0 || plain.contains("$") else { throw error }
                try assemble(false).write(to:tex,atomically:true,encoding:.utf8)
                review.formUnion(pages.filter{ p in p.blocks.contains{ $0.text.contains("$") || $0.kind == "equation" }}.map(\.number))
                log = try compile(work)
            }
        } catch {
            if let bytes = try? Data(contentsOf:work.appendingPathComponent("compiler.txt")) {
                try? bytes.write(to:folder.appendingPathComponent("compiler.txt"),options:.atomic)
            }
            throw error
        }
        let starts = log.components(separatedBy:"\n").filter{ $0.hasPrefix("RPDFSTART:") }.compactMap{Int($0.split(separator:":").last ?? "")}
        guard starts.count == pages.count, starts.first == 1, zip(starts,starts.dropFirst()).allSatisfy({ $0 < $1 }),
              let translated = PDFDocument(url:work.appendingPathComponent("Translation.pdf")),
              translated.pageCount >= (starts.last ?? 0) else { throw AIError(tr("无法核对译文页码。","Could not verify page alignment.")) }
        var current = 1
        for line in log.split(separator:"\n") {
            if line.hasPrefix("RPDFSTART:"),let n=Int(line.split(separator:":")[1]) { current=n }
            if line.contains("Missing character:") || line.contains("Overfull \\hbox") || line.contains("Overfull \\vbox") { review.insert(current) }
        }
        let result = TranslationEdition(starts:starts,review:review.sorted(),figures:figures,equations:equations,total:translated.pageCount)
        try paired(original:original,translation:translated,starts:starts,destination:work.appendingPathComponent("Parallel.pdf"))
        try JSONEncoder().encode(result).write(to:work.appendingPathComponent("edition.json"))
        try Task.checkCancellation()
        // Move a complete edition into place only after both PDFs open.
        let ready = folder.appendingPathComponent("edition",isDirectory:true)
        let old = folder.appendingPathComponent("old-"+UUID().uuidString)
        if fm.fileExists(atPath:ready.path) { try fm.moveItem(at:ready,to:old) }
        do { try fm.moveItem(at:work,to:ready) }
        catch { try? fm.moveItem(at:old,to:ready); throw error }
        try? fm.removeItem(at:old)
        try? fm.removeItem(at:folder.appendingPathComponent("compiler.txt"))
        return result
    }

    static func paired(original:PDFDocument,translation:PDFDocument,starts:[Int],destination:URL) throws {
        let size = CGSize(width:595,height:842)
        var media = CGRect(x:0,y:0,width:size.width*2+6,height:size.height)
        guard let pdf = CGContext(destination as CFURL,mediaBox:&media,nil) else { throw AIError("PDF output") }
        var index = 0
        for n in 0..<translation.pageCount {
            try Task.checkCancellation()
            if index+1 < starts.count && n+1 >= starts[index+1] { index += 1 }
            guard let left = original.page(at:index)?.pageRef, let right = translation.page(at:n)?.pageRef else {
                throw AIError(tr("原文与译文页码未能对齐。","Source and translation did not align."))
            }
            autoreleasepool {
                pdf.beginPDFPage(nil)
                pdf.setFillColor(red:0.89,green:0.92,blue:0.91,alpha:1)
                pdf.fill(CGRect(x:595,y:0,width:6,height:size.height))
                for (ref,x) in [(left,CGFloat(0)),(right,CGFloat(601))] {
                    pdf.saveGState()
                    let target = CGRect(x:x,y:0,width:size.width,height:size.height)
                    pdf.clip(to:target)
                    pdf.concatenate(ref.getDrawingTransform(.cropBox,rect:target,rotate:0,preserveAspectRatio:true))
                    pdf.drawPDFPage(ref)
                    pdf.restoreGState()
                }
                pdf.endPDFPage()
            }
        }
        pdf.closePDF()
        guard PDFDocument(url:destination)?.pageCount == translation.pageCount else { throw AIError("Parallel PDF") }
    }
}
