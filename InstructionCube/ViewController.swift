import UIKit
import WebKit
import WidgetKit

class ViewController: UIViewController, WKScriptMessageHandler, WKNavigationDelegate {
    private(set) var webView: WKWebView!
    var onTabSync: ((String) -> Void)?
    private var pageLoaded = false
    private var pendingPage: String?

    // Native tab bar asks the page to switch.
    func switchPage(_ page: String) {
        guard pageLoaded else { pendingPage = page; return }
        webView.evaluateJavaScript("window.switchTab && window.switchTab('\(page)')", completionHandler: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pageLoaded = true
        if let page = pendingPage { pendingPage = nil; switchPage(page) }
    }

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
        let liveThumb = CubeLive.coverThumbnailDataURI() ?? ""
        let liveScript = WKUserScript(
            source: "window.__cubeLive = {selected: \(CubeLive.hasSource()), thumb: \"\(liveThumb)\"};",
            injectionTime: .atDocumentStart, forMainFrameOnly: true)
        ucc.addUserScript(liveScript)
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
        webView.navigationDelegate = self
        view.addSubview(webView)

        if let url = Bundle.main.url(forResource: "index", withExtension: "html"),
           let html = try? String(contentsOf: url, encoding: .utf8) {
            webView.loadHTMLString(html, baseURL: URL(string: "https://cube.local/"))
        }
    }

    private func jsEscape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\n", with: " ")
    }

    // JS: window.webkit.messageHandlers.cube.postMessage(kind)
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard let kind = message.body as? String else { return }
        if kind.hasPrefix("tab:") { onTabSync?(String(kind.dropFirst(4))); return }
        if kind.hasPrefix("sync:") {
            let json = String(kind.dropFirst(5))
            if let data = json.data(using: .utf8),
               let state = try? JSONDecoder().decode(CubeSharedState.self, from: data) {
                CubeStore.save(state)
            }
            return
        }
        if kind == "pickLive" {
            CubeLive.pick(from: self) { [weak self] result in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    switch result {
                    case .success(let thumb):
                        self.webView.evaluateJavaScript(
                            "window.cubeLivePicked && window.cubeLivePicked('\(thumb)')", completionHandler: nil)
                    case .failure(let error):
                        self.webView.evaluateJavaScript(
                            "window.cubeLiveError && window.cubeLiveError('\(self.jsEscape(error.message))')", completionHandler: nil)
                    }
                }
            }
            return
        }
        if kind == "pickBg" {
            CubeBgPicker.pick(from: self) { [weak self] result in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    switch result {
                    case .success(let uri):
                        self.webView.evaluateJavaScript("window.cubeBgPicked && window.cubeBgPicked('\(uri)')", completionHandler: nil)
                    case .failure(let error):
                        self.webView.evaluateJavaScript("window.cubeLiveError && window.cubeLiveError('\(self.jsEscape(error.message))')", completionHandler: nil)
                    }
                }
            }
            return
        }
        if kind.hasPrefix("setBg:") {
            let b64 = String(kind.dropFirst(6))
            if let data = Data(base64Encoded: b64), let img = UIImage(data: data), CubeStore.setBackground(img) {
                var state = CubeStore.load(); state.wallpaperPreset = "custom"; CubeStore.save(state)
                let thumb = CubeStore.backgroundThumbnailDataURI() ?? ""
                webView.evaluateJavaScript("window.cubeBgDone && window.cubeBgDone('\(thumb)')", completionHandler: nil)
            } else {
                webView.evaluateJavaScript("window.cubeLiveError && window.cubeLiveError('背景存不了，换一张图试试')", completionHandler: nil)
            }
            return
        }
        if kind == "generateLive" {
            CubeLive.generate(progress: { [weak self] message in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.webView.evaluateJavaScript(
                        "window.cubeLiveProgress && window.cubeLiveProgress('\(self.jsEscape(message))')", completionHandler: nil)
                }
            }, completion: { [weak self] result in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    switch result {
                    case .success(let message):
                        self.webView.evaluateJavaScript(
                            "window.cubeLiveDone && window.cubeLiveDone('\(self.jsEscape(message))')", completionHandler: nil)
                    case .failure(let error):
                        self.webView.evaluateJavaScript(
                            "window.cubeLiveError && window.cubeLiveError('\(self.jsEscape(error.message))')", completionHandler: nil)
                    }
                }
            })
            return
        }
        if kind == "refreshLock" {
            let name = "羊羊待办·刷新"
            let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? name
            if let url = URL(string: "shortcuts://run-shortcut?name=\(encoded)") {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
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


// MARK: - Native tab bar (system Liquid Glass on iOS 26, standard tab bar before)
class RootTabController: UITabBarController, UITabBarControllerDelegate {
    private let webVC = ViewController()
    private let pages = ["discover", "calendar", "tasks", "notes", "mine"]
    private var syncingFromJS = false

    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
        let bg = UIColor(red: 1.0, green: 0.96, blue: 0.97, alpha: 1)
        view.backgroundColor = bg

        let titles = ["发现", "日历", "任务", "便签", "我的"]
        let symbols = ["safari", "calendar", "checkmark.circle", "note.text", "person.crop.circle"]
        viewControllers = pages.enumerated().map { i, _ in
            let vc = UIViewController()
            vc.view.backgroundColor = bg
            vc.tabBarItem = UITabBarItem(title: titles[i], image: UIImage(systemName: symbols[i]), tag: i)
            return vc
        }
        // No custom background/appearance: let the system draw the bar
        // (Liquid Glass floating bar on iOS 26, translucent blur before).
        tabBar.tintColor = UIColor(red: 0.17, green: 0.14, blue: 0.22, alpha: 1)
        tabBar.unselectedItemTintColor = UIColor(red: 0.55, green: 0.52, blue: 0.60, alpha: 1)

        webVC.onTabSync = { [weak self] page in
            guard let self, let idx = self.pages.firstIndex(of: page), idx != self.selectedIndex else { return }
            self.syncingFromJS = true
            self.selectedIndex = idx
            self.attachWebView()
            self.syncingFromJS = false
        }
        _ = webVC.view // force web view creation
        attachWebView()
    }

    private func attachWebView() {
        guard let host = selectedViewController?.view, let web = webVC.webView else { return }
        if web.superview !== host {
            web.removeFromSuperview()
            web.frame = host.bounds
            web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            host.addSubview(web)
        }
    }

    func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
        attachWebView()
        if !syncingFromJS { webVC.switchPage(pages[selectedIndex]) }
    }

}

