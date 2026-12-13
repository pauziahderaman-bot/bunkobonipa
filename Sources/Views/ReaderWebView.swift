import SwiftUI
import WebKit

struct ReaderStyle: Equatable {
    var bg: String
    var fg: String
    var link: String
    var fontScale: Int
    var lineHeight: Double
    var font: String
    var hasNext: Bool

    var json: String {
        let d: [String: Any] = ["bg": bg, "fg": fg, "link": link, "fontScale": fontScale,
                                "lineHeight": lineHeight, "font": font, "hasNext": hasNext]
        guard let data = try? JSONSerialization.data(withJSONObject: d),
              let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }
}

struct ReaderWebView: UIViewRepresentable {
    @ObservedObject var model: ReaderModel
    var style: ReaderStyle

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let ucc = WKUserContentController()
        ucc.add(context.coordinator, name: "bb")
        ucc.addUserScript(WKUserScript(source: ReaderScript.source,
                                       injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        config.userContentController = ucc
        config.allowsInlineMediaPlayback = true

        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.navigationDelegate = context.coordinator
        context.coordinator.webView = web
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        let c = context.coordinator
        c.model = model
        c.style = style
        if c.loadedRequestID != model.request.id {
            c.loadedRequestID = model.request.id
            c.load(model.request, in: web)
        } else if c.appliedStyle != style {
            c.applyStyle(web)
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "bb")
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var model: ReaderModel
        weak var webView: WKWebView?
        var style: ReaderStyle?
        var appliedStyle: ReaderStyle?
        var loadedRequestID = -1
        var pending: ChapterRequest?

        init(model: ReaderModel) { self.model = model }

        func load(_ req: ChapterRequest, in web: WKWebView) {
            guard model.book.spine.indices.contains(req.index) else { return }
            var url = model.rootDir.appendingPathComponent(model.book.spine[req.index].href)
            if let f = req.fragment, !f.isEmpty,
               let enc = f.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed),
               let u = URL(string: url.absoluteString + "#" + enc) {
                url = u
            }
            pending = req
            web.loadFileURL(url, allowingReadAccessTo: model.rootDir)
        }

        func applyStyle(_ web: WKWebView) {
            guard let s = style else { return }
            appliedStyle = s
            web.evaluateJavaScript("window.__bb && window.__bb.apply(\(s.json))", completionHandler: nil)
        }

        // MARK: WKNavigationDelegate

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            applyStyle(webView)
            guard let p = pending else { return }
            pending = nil
            let hasFragment = !(p.fragment ?? "").isEmpty
            if !hasFragment, p.progress > 0 {
                let js1 = "window.__bb && window.__bb.restore(\(p.progress))"
                let js2 = "window.__bb && window.__bb.restoreLate(\(p.progress))"
                webView.evaluateJavaScript(js1, completionHandler: nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak webView] in
                    webView?.evaluateJavaScript(js2, completionHandler: nil)
                }
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard navigationAction.navigationType == .linkActivated,
                  let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            if url.isFileURL {
                let root = model.rootDir.resolvingSymlinksInPath().path
                let full = url.resolvingSymlinksInPath().path
                if full.hasPrefix(root + "/") {
                    if let cur = webView.url, cur.resolvingSymlinksInPath().path == full {
                        decisionHandler(.allow)      // same-page anchor
                        return
                    }
                    let rel = String(full.dropFirst(root.count + 1))
                    model.openLink(path: rel, fragment: url.fragment)
                }
                decisionHandler(.cancel)
                return
            }
            if url.scheme == "http" || url.scheme == "https" {
                UIApplication.shared.open(url)
            }
            decisionHandler(.cancel)
        }

        // MARK: WKScriptMessageHandler

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let t = body["t"] as? String else { return }
            switch t {
            case "tap":
                model.showChrome.toggle()
            case "progress":
                if let p = body["p"] as? Double { model.report(progress: p) }
            case "next":
                model.next()
            default:
                break
            }
        }
    }
}
