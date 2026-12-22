import CWebKitGTK
import Foundation

nonisolated public final class WKContentRuleList: @unchecked Sendable {
    public let identifier: String
    let filter: OpaquePointer

    init(identifier: String, adopting filter: OpaquePointer) {
        self.identifier = identifier
        self.filter = filter
    }

    deinit { webkit_user_content_filter_unref(filter) }
}

@MainActor
open class WKContentRuleListStore {
    let store: OpaquePointer

    private static let defaultStore = WKContentRuleListStore(
        directory: URL(fileURLWithPath: String(cString: g_get_user_data_dir()))
            .appendingPathComponent(ProcessInfo.processInfo.processName)
            .appendingPathComponent("WebKit")
            .appendingPathComponent("ContentRuleLists")
    )

    public class func `default`() -> WKContentRuleListStore! { defaultStore }

    public init!(url: URL!) {
        store = webkit_user_content_filter_store_new(url.path)
    }

    private init(directory: URL) {
        store = webkit_user_content_filter_store_new(directory.path)
    }

    isolated deinit { g_object_unref(gpointer(store)) }

    public func compileContentRuleList(forIdentifier identifier: String!, encodedContentRuleList: String!,
                                       completionHandler: @escaping @MainActor @Sendable (WKContentRuleList?, (any Error)?) -> Void) {
        let request = CompileRequest(identifier: identifier, completion: completionHandler)
        swift_openui_wk_filter_store_save(store, identifier, encodedContentRuleList, { filter, message, context in
            guard let context else { return }
            let request = Unmanaged<CompileRequest>.fromOpaque(context).takeRetainedValue()
            let reason = message.map { String(cString: $0) }
            MainActor.assumeIsolated { request.finish(filter: filter, failure: reason) }
        }, Unmanaged.passRetained(request).toOpaque())
    }

    public func compileContentRuleList(forIdentifier identifier: String!, encodedContentRuleList: String!) async throws -> WKContentRuleList? {
        try await withCheckedThrowingContinuation { continuation in
            compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: encodedContentRuleList) { list, error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume(returning: list) }
            }
        }
    }
}

private final class CompileRequest {
    let identifier: String
    let completion: @MainActor @Sendable (WKContentRuleList?, (any Error)?) -> Void

    init(identifier: String, completion: @escaping @MainActor @Sendable (WKContentRuleList?, (any Error)?) -> Void) {
        self.identifier = identifier
        self.completion = completion
    }

    func finish(filter: OpaquePointer?, failure: String?) {
        let list = filter.map { WKContentRuleList(identifier: identifier, adopting: $0) }
        let error = failure.map { WKError(.contentRuleListStoreCompileFailed, userInfo: [NSLocalizedFailureReasonErrorKey: $0]) }
        completion(list, error)
    }
}
