import UIKit
import WebKit
import WidgetKit

class ViewController: UIViewController, WKScriptMessageHandler {
    private var webView: WKWebView!

    override func viewDidLoad() {
        super.viewDidLoad()
        let bg = UIColor(red: 1.0, green: 0.96, blue: 0.97, alpha: 1)
        view.backgroundColor = bg

        let config = WKWebViewConfiguration()
        // default() data store keeps localStorage persistent across launches.
        config.websiteDataStore = WKWebsiteDataStore.default()
        let ucc = WKUserContentController()
        ucc.add(self, name: "cube")
        if let shared = CubeStore.rawJSON() {
            let script = WKUserScript(source: "window.__cubeShared = \(shared);",
                                      injectionTime: .atDocumentStart, forMainFrameOnly: true)
            ucc.addUserScript(script)
        }
        if let bg = CubeStore.backgroundThumbnailDataURI() {
            let script = WKUserScript(source: "window.__cubeBg = \"\(bg)\";",
                                      injectionTime: .atDocumentStart, forMainFrameOnly: true)
            ucc.addUserScript(script)
        }
        config.userContentController = ucc

        webView = WKWebView(frame: view.bounds, configuration: config)
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.isOpaque = false
        webView.backgroundColor = bg
        webView.scrollView.backgroundColor = bg
        webView.scrollView.bounces = false
        webView.scrollView.alwaysBounceVertical = false
        webView.scrollView.showsVerticalScrollIndicator = false
        webView.scrollView.showsHorizontalScrollIndicator = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        view.addSubview(webView)

        if let url = Bundle.main.url(forResource: "index", withExtension: "html"),
           let html = try? String(contentsOf: url, encoding: .utf8) {
            webView.loadHTMLString(html, baseURL: URL(string: "https://cube.local/"))
        }
    }

    // JS: window.webkit.messageHandlers.cube.postMessage(kind)
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard let kind = message.body as? String else { return }
        if kind.hasPrefix("sync:") {
            let json = String(kind.dropFirst(5))
            if let data = json.data(using: .utf8),
               let state = try? JSONDecoder().decode(CubeSharedState.self, from: data) {
                CubeStore.save(state)
            }
            return
        }
        switch kind {
        case "success":
            let g = UINotificationFeedbackGenerator(); g.prepare(); g.notificationOccurred(.success)
        case "error":
            let g = UINotificationFeedbackGenerator(); g.prepare(); g.notificationOccurred(.error)
        case "selection":
            let g = UISelectionFeedbackGenerator(); g.prepare(); g.selectionChanged()
        case "medium":
            let g = UIImpactFeedbackGenerator(style: .medium); g.prepare(); g.impactOccurred()
        case "heavy":
            let g = UIImpactFeedbackGenerator(style: .heavy); g.prepare(); g.impactOccurred()
        default: // "light"
            let g = UIImpactFeedbackGenerator(style: .light); g.prepare(); g.impactOccurred()
        }
    }
}
