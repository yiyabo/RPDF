import SwiftUI

// The job owns setup so dismissing the sheet never interrupts a download.
final class TypesetterSetup: ObservableObject {
    @Published private(set) var checking = false
    @Published private(set) var installing = false
    @Published private(set) var stopping = false
    @Published private(set) var ready = false
    @Published private(set) var stage = TypesetterInstaller.Stage.downloading
    @Published private(set) var progress = 0.0
    @Published private(set) var failure = ""
    @Published var deferred = false
    private var tested: URL?
    private var task: Task<Void, Never>?
    private var generation = UUID()
    var working: Bool { checking || installing }

    @MainActor func check() {
        guard !working else {return}
        guard let exe = TranslationExport.compiler else {ready = false; tested = nil; return}
        if tested == exe && ready {return}
        checking = true
        let root = TypesetterInstaller.installed == exe ? exe.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() : nil
        Task {
            let ok = await Task.detached(priority:.utility) {
                do {try TypesetterInstaller.probe(exe, managedRoot:root); return true}
                catch {return false}
            }.value
            tested = exe
            ready = ok
            if ok {failure = ""}
            checking = false
        }
    }
    @MainActor func install() {
        guard !working, !ready else {return}
        deferred = false
        failure = ""
        stage = .downloading
        progress = 0
        installing = true
        let id = UUID()
        generation = id
        task = Task {
            let work = Task.detached(priority:.userInitiated) { [weak self] in
                try await TypesetterInstaller.install { [weak self] stage, amount in
                    Task { @MainActor in
                        guard let self, self.generation == id, self.installing, !self.stopping else {return}
                        self.stage = stage
                        self.progress = amount
                    }
                }
            }
            do {
                try await withTaskCancellationHandler(operation:{try await work.value}, onCancel:{work.cancel()})
                guard let exe = TypesetterInstaller.installed else {
                    throw AIError(tr("未找到排版组件，请重试。","Typesetter not found. Please retry."))
                }
                tested = exe
                ready = true
            } catch {
                if !Task.isCancelled {failure = error.localizedDescription}
            }
            installing = false
            stopping = false
            task = nil
        }
    }
    @MainActor func cancel() {
        guard installing else {return}
        stopping = true
        task?.cancel()
    }
}

struct TypesetterPanel: View {
    @ObservedObject var setup: TypesetterSetup
    private var size: Int { Int((Double(TypesetterInstaller.manifest?.bytes ?? 0)/1_000_000).rounded()) }
    private var title: String {
        if setup.deferred {return tr("仅保存文字","Save text only")}
        return TranslationExport.compiler == nil ? tr("用 XeLaTeX 生成译文 PDF","Typeset PDFs with XeLaTeX") : tr("XeLaTeX 试排失败","XeLaTeX test failed")
    }
    var body: some View {
        HStack(spacing:12) {
            if setup.checking {
                ProgressView().controlSize(.small)
                Text(tr("正在检查本机 XeLaTeX…","Checking local XeLaTeX…"))
            } else if setup.ready {
                Label(tr("XeLaTeX 已就绪","XeLaTeX is ready"), systemImage:"checkmark.circle.fill")
            } else if setup.installing {
                VStack(alignment:.leading, spacing:5) {
                    Text(setup.stopping ? tr("正在取消…","Cancelling…") : setup.stage.label + " · \(Int(setup.progress * 100))%")
                        .monospacedDigit()
                    ProgressView(value:setup.progress)
                }
                Button(tr("取消","Cancel")) {setup.cancel()}.disabled(setup.stopping)
            } else {
                VStack(alignment:.leading,spacing:4) {
                    Text(title).fontWeight(.medium)
                    if !setup.deferred {
                        Text(setup.failure.isEmpty ? tr("仅供 RPDF 使用，无需管理员权限。","Private to RPDF. No admin access needed.") : setup.failure)
                            .font(.system(size:12)).foregroundStyle(setup.failure.isEmpty ? Color.muted : Color(0xAB5435))
                            .fixedSize(horizontal:false,vertical:true).lineLimit(3)
                    }
                }
                Spacer(minLength:0)
                if !setup.deferred {
                    Button(tr("稍后","Later")) {setup.deferred = true}.buttonStyle(.plain).foregroundStyle(Color.muted)
                }
                Button {setup.install()} label:{
                    Label((setup.failure.isEmpty ? tr("一键安装","Install") : tr("重试","Retry")) + " · \(size) MB",systemImage:"arrow.down.circle")
                }.controlSize(.large).buttonStyle(.borderedProminent).foregroundStyle(.white)
            }
        }.font(.system(size:13)).foregroundStyle(Color.pine)
    }
}
