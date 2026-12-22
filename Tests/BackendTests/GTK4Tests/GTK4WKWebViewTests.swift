import XCTest
import CGTK
import CWebKitGTK
import Foundation
import Network
@testable import WebKit

@MainActor
final class GTK4WKWebViewTests: XCTestCase {
    private static let timeout: TimeInterval = 20

    override class func setUp() {
        super.setUp()
        if gtk_is_initialized() == 0 { _ = gtk_init_check() }
    }


    func testScriptMessageHandlerReceivesPostedObject() {
        requireGTK()
        let recorder = Recorder()
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(recorder, name: "probe")
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.load(URLRequest(url: page("<script>window.webkit.messageHandlers.probe.postMessage({ id: 'a', value: 'b', n: 3 })</script>")))
        spin { !recorder.messages.isEmpty }
        let body = recorder.messages.first as? [String: Any]
        XCTAssertEqual(body?["id"] as? String, "a")
        XCTAssertEqual(body?["value"] as? String, "b")
        XCTAssertEqual(body?["n"] as? Int, 3)
        XCTAssertEqual(recorder.messageNames, ["probe"])
    }

    func testRemovedScriptMessageHandlerIsGoneFromThePage() {
        requireGTK()
        let recorder = Recorder()
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(recorder, name: "probe")
        configuration.userContentController.removeScriptMessageHandler(forName: "probe")
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = recorder
        webView.load(URLRequest(url: page("<title>t</title>")))
        spin { recorder.finished == 1 }
        let result = evaluate(webView, "typeof window.webkit?.messageHandlers?.probe")
        XCTAssertEqual(result.value as? String, "undefined")
    }

    func testEvaluateJavaScriptFollowsWebKitResultRules() {
        requireGTK()
        let recorder = Recorder()
        let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        webView.navigationDelegate = recorder
        webView.load(URLRequest(url: page("<title>t</title>")))
        spin { recorder.finished == 1 }

        XCTAssertEqual(evaluate(webView, "1 + 1").value as? Int, 2)
        XCTAssertEqual(evaluate(webView, "'text'").value as? String, "text")
        let array = (evaluate(webView, "({ a: [1, 'b'] })").value as? [String: Any])?["a"] as? [Any]
        XCTAssertEqual(array?.first as? Int, 1)
        XCTAssertEqual(array?.last as? String, "b")
        XCTAssertTrue(evaluate(webView, "null").value is NSNull)
        XCTAssertEqual((evaluate(webView, "new Date(1500)").value as? Date)?.timeIntervalSince1970, 1.5)

        let undefined = evaluate(webView, "undefined")
        XCTAssertNil(undefined.value)
        XCTAssertNil(undefined.error)

        let thrown = evaluate(webView, "throw new Error('boom')")
        XCTAssertEqual((thrown.error as? WKError)?.code, .javaScriptExceptionOccurred)
        XCTAssertNotNil((thrown.error as? WKError)?.userInfo[WKJavaScriptExceptionMessageErrorKey])

        XCTAssertEqual((evaluate(webView, "(function () {})").error as? WKError)?.code, .javaScriptResultTypeIsUnsupported)
        XCTAssertEqual((evaluate(webView, "Promise.resolve(1)").error as? WKError)?.code, .javaScriptResultTypeIsUnsupported)
    }

    func testCancelledNavigationActionNeverLoadsTheFrame() {
        requireGTK()
        let recorder = Recorder()
        let report = { (name: String) in "<script>window.webkit.messageHandlers.probe.postMessage('\(name)')</script>" }
        let refused = page(report("refused"))
        let allowed = page(report("allowed"))
        recorder.refuses = { $0 == refused }
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(recorder, name: "probe")
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = recorder
        webView.load(URLRequest(url: page("<iframe src='\(refused.absoluteString)'></iframe><iframe src='\(allowed.absoluteString)'></iframe>")))
        spin { recorder.finished == 1 }
        XCTAssertTrue(recorder.actions.contains(refused))
        XCTAssertTrue(recorder.actions.contains(allowed))
        XCTAssertEqual(recorder.messages.compactMap { $0 as? String }, ["allowed"])
    }

    func testNavigationActionsReportTheDownloadAttribute() {
        requireGTK()
        let recorder = Recorder()
        recorder.refuses = { $0?.path == "/target" }
        let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        webView.navigationDelegate = recorder
        webView.loadHTMLString("<a id='download' href='/target' download='name.txt'>d</a><a id='plain' href='/target'>p</a>",
                               baseURL: URL(string: "http://download-attribute.invalid/"))
        spin { recorder.finished == 1 }
        for link in ["download", "plain"] {
            let count = recorder.downloads.count
            webView.evaluateJavaScript("document.getElementById('\(link)').click()")
            spin { recorder.downloads.count == count + 1 }
        }
        XCTAssertEqual(recorder.downloads, [false, true, false])
    }

    func testUndisplayableResponseIsReportedAndCancelled() {
        requireGTK()
        let recorder = Recorder()
        let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        webView.navigationDelegate = recorder
        webView.load(URLRequest(url: URL(string: "data:application/octet-stream,binary")!))
        spin { !recorder.provisionalFailures.isEmpty }
        XCTAssertEqual(recorder.responses, [false])
        XCTAssertEqual(recorder.finished, 0)
    }

    func testContentRuleListBlocksMatchingSubresources() {
        requireGTK()
        let probe = "<script>fetch('data:text/plain,x').then(() => 'loaded', () => 'blocked')"
            + ".then(v => window.webkit.messageHandlers.probe.postMessage(v))</script>"
        let compiled = compile(#"[{"trigger":{"url-filter":"^data:text/plain"},"action":{"type":"block"}}]"#)
        XCTAssertNil(compiled.error)
        guard let rules = compiled.list else { return XCTFail("rules did not compile") }

        let blocked = Recorder()
        let blockedConfiguration = WKWebViewConfiguration()
        blockedConfiguration.websiteDataStore = .nonPersistent()
        blockedConfiguration.userContentController.add(blocked, name: "probe")
        blockedConfiguration.userContentController.add(rules)
        let blockedView = WKWebView(frame: .zero, configuration: blockedConfiguration)
        blockedView.load(URLRequest(url: page(probe)))

        let open = Recorder()
        let openConfiguration = WKWebViewConfiguration()
        openConfiguration.websiteDataStore = .nonPersistent()
        openConfiguration.userContentController.add(open, name: "probe")
        let openView = WKWebView(frame: .zero, configuration: openConfiguration)
        openView.load(URLRequest(url: page(probe)))

        spin { !blocked.messages.isEmpty && !open.messages.isEmpty }
        XCTAssertEqual(blocked.messages.first as? String, "blocked")
        XCTAssertEqual(open.messages.first as? String, "loaded")
    }

    func testInvalidContentRulesFailToCompile() {
        requireGTK()
        let compiled = compile("not json")
        XCTAssertNil(compiled.list)
        XCTAssertEqual((compiled.error as? WKError)?.code, .contentRuleListStoreCompileFailed)
    }

    func testNewWindowIsRefusedWhenTheUIDelegateReturnsNil() {
        requireGTK()
        let recorder = Recorder()
        let configuration = WKWebViewConfiguration()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.userContentController.add(recorder, name: "probe")
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.uiDelegate = recorder
        webView.navigationDelegate = recorder
        webView.load(URLRequest(url: page("<script>window.webkit.messageHandlers.probe.postMessage(String(window.open('about:blank') === null))</script>")))
        spin { !recorder.messages.isEmpty }
        XCTAssertEqual(recorder.messages.first as? String, "true")
        XCTAssertEqual(recorder.windowRequests, 1)
    }

    func testNewWindowOpensInTheReturnedWebView() {
        requireGTK()
        let recorder = Recorder()
        recorder.opensWindows = true
        let configuration = WKWebViewConfiguration()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.userContentController.add(recorder, name: "probe")
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.uiDelegate = recorder
        webView.load(URLRequest(url: page("<script>window.webkit.messageHandlers.probe.postMessage(String(window.open('about:blank') === null))</script>")))
        spin { !recorder.messages.isEmpty }
        XCTAssertEqual(recorder.messages.first as? String, "false")
        XCTAssertEqual(recorder.opened.count, 1)
    }

    func testWebContentProcessTerminationReachesTheDelegate() {
        requireGTK()
        let recorder = Recorder()
        let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        webView.navigationDelegate = recorder
        webView.load(URLRequest(url: page("<title>t</title>")))
        spin { recorder.finished == 1 }
        webkit_web_view_terminate_web_process(webView.view)
        spin { recorder.terminated == 1 }
        XCTAssertEqual(recorder.terminated, 1)
    }

    func testPreferencesReachWebKitGTKSettings() {
        requireGTK()
        let configuration = WKWebViewConfiguration()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.preferences.inactiveSchedulingPolicy = .none
        configuration.suppressesIncrementalRendering = true
        let quiet = settings(of: WKWebView(frame: .zero, configuration: configuration))
        XCTAssertEqual(webkit_settings_get_javascript_can_open_windows_automatically(quiet), 0)
        XCTAssertEqual(swift_openui_wk_settings_get_feature(quiet, WKWebViewConfiguration.hiddenPageTimerThrottling), 0)
        XCTAssertNotEqual(swift_openui_wk_settings_get_feature(quiet, WKWebViewConfiguration.incrementalRenderingSuppression), 0)

        let defaults = settings(of: WKWebView(frame: .zero, configuration: WKWebViewConfiguration()))
        XCTAssertNotEqual(swift_openui_wk_settings_get_feature(defaults, WKWebViewConfiguration.hiddenPageTimerThrottling), 0)
        XCTAssertEqual(swift_openui_wk_settings_get_feature(defaults, WKWebViewConfiguration.incrementalRenderingSuppression), 0)
    }

    func testMediaTypesRequiringUserActionSetTheAutoplayPolicy() {
        requireGTK()
        let expectations: [(WKAudiovisualMediaTypes, WebKitAutoplayPolicy)] = [
            (.all, WEBKIT_AUTOPLAY_DENY), (.audio, WEBKIT_AUTOPLAY_ALLOW_WITHOUT_SOUND), ([], WEBKIT_AUTOPLAY_ALLOW),
        ]
        for (types, policy) in expectations {
            let configuration = WKWebViewConfiguration()
            configuration.mediaTypesRequiringUserActionForPlayback = types
            let webView = WKWebView(frame: .zero, configuration: configuration)
            XCTAssertEqual(webkit_website_policies_get_autoplay_policy(webkit_web_view_get_website_policies(webView.view)), policy)
        }
    }

    func testWebViewsShareTheirDataStoresSession() {
        requireGTK()
        let store = WKWebsiteDataStore.nonPersistent()
        let first = WKWebViewConfiguration()
        first.websiteDataStore = store
        let second = WKWebViewConfiguration()
        second.websiteDataStore = store
        let other = WKWebViewConfiguration()
        other.websiteDataStore = .nonPersistent()
        let sessions = [first, second, other].map { webkit_web_view_get_network_session(WKWebView(frame: .zero, configuration: $0).view) }
        XCTAssertEqual(sessions[0], sessions[1])
        XCTAssertNotEqual(sessions[0], sessions[2])
        XCTAssertNotEqual(webkit_network_session_is_ephemeral(sessions[0]), 0)
        XCTAssertEqual(webkit_network_session_is_ephemeral(webkit_web_view_get_network_session(
            WKWebView(frame: .zero, configuration: WKWebViewConfiguration()).view)), 0)
    }

    func testConfigurationIsCopiedButSharesTheContentController() {
        requireGTK()
        let configuration = WKWebViewConfiguration()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        XCTAssertFalse(webView.configuration === configuration)
        XCTAssertTrue(webView.configuration.userContentController === configuration.userContentController)
        XCTAssertTrue(webView.configuration.websiteDataStore === configuration.websiteDataStore)
    }

    private func requireGTK() {
        XCTAssertNotEqual(gtk_is_initialized(), 0, "GTK must be initialized (run under a display)")
    }

    func testDataStoreProxyCarriesEveryRequest() throws {
        requireGTK()
        let proxy = try LoopbackProxy(answer: "<script>window.webkit.messageHandlers.probe.postMessage('proxied')</script>")
        defer { proxy.stop() }
        let recorder = Recorder()
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.websiteDataStore.proxyConfigurations = [proxyConfiguration(port: proxy.port)]
        configuration.userContentController.add(recorder, name: "probe")
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.load(URLRequest(url: URL(string: "http://through-proxy.invalid/page?q=1")!))
        spin { !recorder.messages.isEmpty }
        XCTAssertEqual(recorder.messages.first as? String, "proxied")
        XCTAssertEqual(proxy.requestLines.first, "GET http://through-proxy.invalid/page?q=1 HTTP/1.1")
    }

    func testLoopbackDestinationsBypassTheDataStoreProxy() throws {
        requireGTK()
        let proxy = try LoopbackProxy(answer: "<script>window.webkit.messageHandlers.probe.postMessage('proxied')</script>")
        defer { proxy.stop() }
        let origin = try LoopbackProxy(answer: "<script>window.webkit.messageHandlers.probe.postMessage('direct')</script>")
        defer { origin.stop() }
        let recorder = Recorder()
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.websiteDataStore.proxyConfigurations = [proxyConfiguration(port: proxy.port)]
        configuration.userContentController.add(recorder, name: "probe")
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.load(URLRequest(url: URL(string: "http://127.0.0.1:\(origin.port)/page")!))
        spin { !recorder.messages.isEmpty }
        XCTAssertEqual(recorder.messages.first as? String, "direct")
        XCTAssertEqual(origin.requestLines.first, "GET /page HTTP/1.1")
        XCTAssertTrue(proxy.requestLines.isEmpty)
    }

    func testDataStoreProxyFailsClosed() throws {
        requireGTK()
        let closedPort = try LoopbackProxy.unusedPort()
        let recorder = Recorder()
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.websiteDataStore.proxyConfigurations = [proxyConfiguration(port: closedPort)]
        configuration.userContentController.add(recorder, name: "probe")
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = recorder
        webView.load(URLRequest(url: URL(string: "http://example.com/")!))
        spin { !recorder.provisionalFailures.isEmpty }
        XCTAssertEqual(recorder.finished, 0)
        XCTAssertTrue(recorder.messages.isEmpty)
    }

    private func proxyConfiguration(port: UInt16) -> ProxyConfiguration {
        var configuration = ProxyConfiguration(httpCONNECTProxy: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!), tlsOptions: nil)
        configuration.allowFailover = false
        configuration.excludedDomains = []
        return configuration
    }

    private func page(_ html: String) -> URL {
        URL(string: "data:text/html;charset=utf-8," + html.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)!
    }

    private func spin(until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(Self.timeout)
        while !condition(), Date() < deadline { _ = g_main_context_iteration(nil, 1) }
        XCTAssertTrue(condition(), "condition not reached within \(Self.timeout) s")
    }

    private func spin(_ condition: () -> Bool) { spin(until: condition) }

    private func evaluate(_ webView: WKWebView, _ script: String) -> (value: Any?, error: (any Error)?) {
        let box = ResultBox<(value: Any?, error: (any Error)?)>()
        webView.evaluateJavaScript(script) { value, error in box.value = (value, error) }
        spin { box.value != nil }
        return box.value ?? (nil, nil)
    }

    private func compile(_ json: String) -> (list: WKContentRuleList?, error: (any Error)?) {
        let box = ResultBox<(list: WKContentRuleList?, error: (any Error)?)>()
        let identifier = "swiftopenui.tests.\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(identifier)
        WKContentRuleListStore(url: directory).compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: json) { list, error in
            box.value = (list, error)
        }
        spin { box.value != nil }
        return box.value ?? (nil, nil)
    }

    private func settings(of webView: WKWebView) -> OpaquePointer {
        webkit_web_view_get_settings(webView.view)
    }
}

@MainActor
private final class ResultBox<Value> {
    var value: Value?
}

@MainActor
private final class Recorder: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    var messages: [Any] = []
    var messageNames: [String] = []
    var actions: [URL?] = []
    var downloads: [Bool] = []
    var responses: [Bool] = []
    var finished = 0
    var provisionalFailures: [any Error] = []
    var failures: [any Error] = []
    var terminated = 0
    var windowRequests = 0
    var opensWindows = false
    var opened: [WKWebView] = []
    var refuses: (URL?) -> Bool = { _ in false }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        messages.append(message.body)
        messageNames.append(message.name)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        actions.append(navigationAction.request.url)
        downloads.append(navigationAction.shouldPerformDownload)
        decisionHandler(refuses(navigationAction.request.url) ? .cancel : .allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void) {
        responses.append(navigationResponse.canShowMIMEType)
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finished += 1 }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failures.append(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        provisionalFailures.append(error)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { terminated += 1 }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        windowRequests += 1
        guard opensWindows else { return nil }
        let created = WKWebView(frame: .zero, configuration: configuration)
        opened.append(created)
        return created
    }
}

private final class LoopbackProxy: @unchecked Sendable {
    let port: UInt16
    private let socketFD: Int32
    private let lock = NSLock()
    private var lines: [String] = []
    private let answer: String

    var requestLines: [String] { lock.withLock { lines } }

    init(answer: String) throws {
        self.answer = answer
        (socketFD, port) = try Self.listen()
        let thread = Thread { [weak self] in self?.acceptLoop() }
        thread.start()
    }

    static func unusedPort() throws -> UInt16 {
        let (fd, port) = try listen()
        close(fd)
        return port
    }

    private static func listen() throws -> (Int32, UInt16) {
        let fd = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        guard fd >= 0 else { throw URLError(.cannotConnectToHost) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bound == 0, Glibc.listen(fd, SOMAXCONN) == 0 else { close(fd); throw URLError(.cannotConnectToHost) }
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
        }
        return (fd, UInt16(bigEndian: address.sin_port))
    }

    func stop() {
        shutdown(socketFD, Int32(SHUT_RDWR))
        close(socketFD)
    }

    private func acceptLoop() {
        while true {
            let client = accept(socketFD, nil, nil)
            guard client >= 0 else { return }
            serve(client)
        }
    }

    private func serve(_ client: Int32) {
        defer { close(client) }
        var received = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while received.range(of: Data("\r\n\r\n".utf8)) == nil {
            let count = read(client, &buffer, buffer.count)
            guard count > 0 else { return }
            received.append(buffer, count: count)
        }
        let line = String(decoding: received, as: UTF8.self).components(separatedBy: "\r\n")[0]
        lock.withLock { lines.append(line) }
        let response = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: \(answer.utf8.count)\r\nConnection: close\r\n\r\n\(answer)"
        _ = response.withCString { write(client, $0, strlen($0)) }
    }
}
