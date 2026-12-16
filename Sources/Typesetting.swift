import AppKit
import SwiftUI
@preconcurrency import WebKit

struct Typeset: NSViewRepresentable {
    @Environment(\.locale) private var displayLocale
    let reader: Reader
    let rows: [Exchange]
    let translation: Bool
    var compact = false
    final class Bridge: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        weak var view: WKWebView?
        weak var reader: Reader?
        var loaded = false
        // A short reply can finish while WebKit is still loading its local scripts.
        var pendingAtLoad: UUID?
        var rows = [Exchange]()
        var translation = false
        var compact = false
        var language = "zh-Hans"
        var fingerprint = ""
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            loaded = true; fingerprint = ""; refresh()
        }
        func webView(_ webView:WKWebView, decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping (WKNavigationActionPolicy)->Void) {
            decisionHandler(action.request.url?.isFileURL==true && action.request.url?.lastPathComponent=="reader.html" ? .allow : .cancel)
        }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { loaded = false; webView.reload() }
        func userContentController(_ userContentController: WKUserContentController,didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let body = message.body as? [String:Any], let reader else { return }
            if compact, let id = body["measure"] as? String, let height = body["height"] as? NSNumber {
                reader.fitInline(resultID:id,height:CGFloat(height.doubleValue))
                return
            }
            if let page = body["page"] as? Int, page>0, page <= (reader.active?.pages ?? 0) { reader.go(page-1) }
            if let id = body["copy"] as? String, let value = rows.first(where:{$0.id.uuidString==id})?.output {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(value,forType:.string)
            }
        }
        func refresh() {
            guard loaded, let view else { return }
            let last = rows.last
            let stamp = "\(rows.count)\(last?.id.uuidString ?? "")\(last?.output.utf8.count ?? 0)\(last?.hint ?? "")\(last?.failure ?? "")\(last?.complete ?? false)"
            if fingerprint==language+stamp { return }
            fingerprint = language+stamp
            let renderedID = last?.id
            let list:[[String:Any]] = rows.map { ["id":$0.id.uuidString,"prompt":$0.prompt,"output":$0.output,"hint":$0.hint,"failure":$0.failure,"pending":!$0.complete && $0.failure.isEmpty,"intro":$0.id == pendingAtLoad] }
            pendingAtLoad = nil
            view.callAsyncJavaScript("document.body.classList.toggle('compact',compact); updateReader(rows, translation, language)",arguments:["rows":list,"translation":translation,"compact":compact,"language":language],in:nil,in:.page) { [weak self] result in
                guard let self, self.rows.last?.id == renderedID else { return }
                if self.compact { self.view?.alphaValue = 1 }
                if case .failure = result {
                    self.view?.callAsyncJavaScript("document.body.innerText=plain",arguments:["plain":self.rows.map{$0.prompt+"\n\n"+$0.output+"\n"+$0.failure}.joined(separator:"\n\n")],in:nil,in:.page,completionHandler:nil)
                }
            }
        }
    }
    func makeCoordinator()->Bridge { Bridge() }
    func makeNSView(context:Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(context.coordinator,name:"reader")
        let view = WKWebView(frame:.zero,configuration:config)
        view.navigationDelegate = context.coordinator
        context.coordinator.reader = reader
        context.coordinator.view = view
        if let file = Bundle.main.url(forResource:"reader",withExtension:"html",subdirectory:"Typeset") {
            view.loadFileURL(file,allowingReadAccessTo:file.deletingLastPathComponent())
        }
        return view
    }
    func updateNSView(_ nsView: WKWebView,context:Context) {
        let bridge = context.coordinator
        bridge.language = displayLocale.identifier.hasPrefix("zh") ? "zh-Hans" : "en"
        // Never show the preceding passage while the WebView swaps its DOM.
        if compact && bridge.rows.last?.id != rows.last?.id { nsView.alphaValue = 0 }
        if !bridge.loaded, let last = rows.last, !last.complete, last.failure.isEmpty {
            bridge.pendingAtLoad = last.id
        }
        bridge.rows = rows; bridge.translation = translation
        bridge.compact = compact
        bridge.refresh()
    }
    static func dismantleNSView(_ v:WKWebView,coordinator:Bridge) {
        v.stopLoading(); v.configuration.userContentController.removeScriptMessageHandler(forName:"reader")
        v.navigationDelegate = nil
    }
}
