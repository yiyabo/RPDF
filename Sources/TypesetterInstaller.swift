import Foundation
import PDFKit
import CryptoKit
import SwiftUI

// Only these pinned archives may be installed. All paths are internal to the
// per-user application directory; no installer scripts or path edits.
enum TypesetterInstaller {
    struct Part: Decodable, Sendable {
        let file:String
        let size:Int64
        let sha256:String
    }
    struct Manifest: Decodable, Sendable {
        let version:String
        let release:String
        let mirrors:[String]
        let platforms:[String:Part]
        let packages:[Part]
        var parts:[Part] { [platforms["macos"]].compactMap{$0} + packages }
        var bytes:Int64 { parts.reduce(0){$0 + $1.size} }
    }
    static let manifest:Manifest? = {
        guard let path = Bundle.main.url(forResource:"Typesetter",withExtension:"json"),
              let data = try? Data(contentsOf:path),
              let info = try? JSONDecoder().decode(Manifest.self,from:data),
              info.platforms["macos"] != nil, !info.packages.isEmpty else { return nil }
        return info
    }()
    static var storage:URL {
        #if CHECK
        if let tmp=ProcessInfo.processInfo.environment["PAPER_TEST"] {
            return URL(fileURLWithPath:tmp).appendingPathComponent("TeX")
        }
        #endif
        return FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("studio.zhijian.PDFReader/Typesetting",isDirectory:true)
    }
    static func binary(_ root:URL) -> URL { root.appendingPathComponent("bin/universal-darwin/xelatex") }
    static var installed:URL? {
        guard let info=manifest else {return nil}
        let root=storage.appendingPathComponent(info.version)
        let exe=binary(root)
        guard FileManager.default.isExecutableFile(atPath:exe.path),
              FileManager.default.fileExists(atPath:root.appendingPathComponent(".ready").path) else {return nil}
        return exe
    }
    enum Stage:Sendable {
        case downloading, verifying, extracting, checking
        var label:String {
            switch self {
            case .downloading: return tr("下载中","Downloading")
            case .verifying: return tr("校验文件","Verifying files")
            case .extracting: return tr("正在安装","Installing")
            case .checking: return tr("验证中文与公式排版","Testing Chinese text and equations")
            }
        }
    }
    typealias Report = @Sendable (Stage,Double) -> Void

    private final class Observer:NSObject,URLSessionTaskDelegate,@unchecked Sendable {
        func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                        newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {
            completionHandler(request.url?.scheme=="https" ? request:nil)
        }
    }
    static func verify(_ file:URL,_ part:Part) throws {
        let fh=try FileHandle(forReadingFrom:file)
        defer{try? fh.close()}
        var hash=SHA256()
        var count:Int64=0
        while let data=try fh.read(upToCount:1024*1024), !data.isEmpty {
            try Task.checkCancellation()
            count += Int64(data.count)
            hash.update(data:data)
        }
        guard count==part.size, hash.finalize().map({String(format:"%02x",$0)}).joined()==part.sha256 else {
            throw AIError(tr("下载文件校验失败，未安装。请重试。","Checksum mismatch. Nothing was installed. Retry."))
        }
    }
    static func fetch(_ part:Part, bases:[String], directory:URL, before:Int64, total:Int64,
                      report:@escaping Report) async throws -> URL {
        let dst=directory.appendingPathComponent(part.file)
        let fm=FileManager.default
        if fm.fileExists(atPath:dst.path) {
            if (try? verify(dst,part)) != nil {return dst}
            try Task.checkCancellation()
            try fm.removeItem(at:dst)
        }
        let config=URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest=60;config.timeoutIntervalForResource=1200
        config.httpCookieStorage=nil;config.urlCredentialStorage=nil;config.urlCache=nil
        let session=URLSession(configuration:config,delegate:Observer(),delegateQueue:nil)
        defer{session.invalidateAndCancel()}
        var last:Error=AIError(tr("无法下载排版组件。","Unable to download the typesetter."))
        for base in bases {
            try Task.checkCancellation()
            guard let url=URL(string:base+part.file),url.scheme=="https" else {continue}
            do {
                report(.downloading,Double(before)/Double(total))
                // The async URLSession download API can omit didWriteData callbacks.
                // Sample the task byte counters until the temporary file is ready.
                let monitor=Task {
                    var last:Int64=0
                    while !Task.isCancelled {
                        let tasks=await session.allTasks
                        guard !Task.isCancelled else {return}
                        if let n=tasks.first?.countOfBytesReceived,n>last,n<=part.size {
                            last=n
                            report(.downloading,Double(before+n)/Double(total))
                        }
                        try await Task.sleep(nanoseconds:100_000_000)
                    }
                }
                defer{monitor.cancel()}
                let (temp,response)=try await session.download(from:url)
                monitor.cancel()
                _ = await monitor.result
                defer{try? fm.removeItem(at:temp)}
                try Task.checkCancellation()
                guard (response as? HTTPURLResponse)?.statusCode == 200 else {throw AIError(tr("下载服务暂时不可用，请稍后重试。","Download unavailable. Please retry."))}
                report(.verifying,Double(before+part.size)/Double(total))
                try verify(temp,part)
                try fm.moveItem(at:temp,to:dst)
                return dst
            }catch{last=error}
        }
        try Task.checkCancellation()
        throw last
    }
    static func unpack(_ archive:URL,into dir:URL) throws {
        let proc=Process()
        proc.executableURL=URL(fileURLWithPath:"/usr/bin/tar")
        proc.arguments=["-xf",archive.path,"-C",dir.path]
        proc.standardOutput=FileHandle.nullDevice;proc.standardError=FileHandle.nullDevice
        proc.standardInput=FileHandle.nullDevice
        proc.environment=["PATH":"/usr/bin:/bin","COPYFILE_DISABLE":"1"]
        try proc.run()
        while proc.isRunning {
            if Task.isCancelled {proc.terminate();proc.waitUntilExit();throw CancellationError()}
            Thread.sleep(forTimeInterval:0.06)
        }
        guard proc.terminationStatus==0 else {throw AIError(tr("解包失败，请检查磁盘空间。","Extraction failed. Check available disk space."))}
    }

    static func probe(_ exe:URL,managedRoot:URL? = nil) throws {
        let fm=FileManager.default
        let job=fm.temporaryDirectory.appendingPathComponent("RPDF-tex-check-"+UUID().uuidString)
        try fm.createDirectory(at:job,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer{try? fm.removeItem(at:job)}
        let tex=try ReadingTeX.preamble(language:"简体中文") + #"""
        \Source{1}
        \RHead{排版测试}
        \RBody{中文与 English}
        \RFormula{\frac{a}{b}=x}{1}
        \end{document}
        """#
        try tex.write(to:job.appendingPathComponent("Translation.tex"),atomically:true,encoding:.utf8)
        let log=try TranslationExport.compile(job,using:exe,managedRoot:managedRoot)
        guard !log.contains("Missing character:"),let rendered=PDFDocument(url:job.appendingPathComponent("Translation.pdf")),
              rendered.pageCount==1, rendered.string?.contains("English")==true else {
            throw AIError(tr("中文与公式试排失败。","The test page did not render correctly."))
        }
    }
    static func install(report:@escaping Report) async throws {
        let fm=FileManager.default
        guard let info=manifest else { throw AIError(tr("缺少下载清单，请重新安装 RPDF。","Missing download manifest. Reinstall RPDF.")) }
        let base=storage
        let target=base.appendingPathComponent(info.version)
        let archives=base.appendingPathComponent("downloads-"+info.version)
        let stage=base.appendingPathComponent("stage-"+UUID().uuidString)
        for dir in [archives,stage] {
            try fm.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        }
        defer{ try? fm.removeItem(at:stage) }
        let root=stage.appendingPathComponent("TinyTeX")
        var before:Int64=0
        for (index,part) in info.parts.enumerated() {
            let url=try await fetch(part,bases:index==0 ? [info.release]:info.mirrors,directory:archives,
                                    before:before,total:info.bytes,report:report)
            before += part.size
            try Task.checkCancellation()
            report(.extracting,Double(before)/Double(info.bytes))
            let dir=index==0 ? stage:root.appendingPathComponent("addons")
            try fm.createDirectory(at:dir,withIntermediateDirectories:true)
            try unpack(url,into:dir)
        }
        try Task.checkCancellation()
        report(.checking,1)
        try probe(binary(root),managedRoot:root)
        try Task.checkCancellation()
        try Data(info.version.utf8).write(to:root.appendingPathComponent(".ready"),options:.atomic)
        let previous=stage.appendingPathComponent("previous")
        if fm.fileExists(atPath:target.path) { try fm.moveItem(at:target,to:previous) }
        do {
            try fm.moveItem(at:root,to:target)
        } catch {
            if fm.fileExists(atPath:previous.path) {try? fm.moveItem(at:previous,to:target)}
            throw error
        }
        try? fm.removeItem(at:archives)
    }
}
