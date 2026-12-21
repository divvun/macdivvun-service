import Foundation

struct FeedbackPayload: Encodable, Sendable {
    let kind: String
    let locale: String?
    let word: String?
    let paragraph: String?
    let comment: String?
    let appBundleID: String?
    let appVersion: String
    let osVersion: String
    let timestamp: String
    let markKind: String?
}

enum FeedbackClient {
    static func submit(_ payload: FeedbackPayload, to endpoint: URL) async throws {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)
        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "MacDivvunFeedback", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "Feedback endpoint returned a non-success status"
            ])
        }
    }

    static func makePayload(prefill: FeedbackPrefill, comment: String?) -> FeedbackPayload {
        let bundle = Bundle.main
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let pinfo = ProcessInfo.processInfo.operatingSystemVersion
        let os = "\(pinfo.majorVersion).\(pinfo.minorVersion).\(pinfo.patchVersion)"
        let timestamp = ISO8601DateFormatter().string(from: Date())
        return FeedbackPayload(
            kind: prefill.kind.rawValue,
            locale: prefill.locale,
            word: prefill.word,
            paragraph: prefill.paragraph,
            comment: comment,
            appBundleID: prefill.appBundleID,
            appVersion: version,
            osVersion: os,
            timestamp: timestamp,
            markKind: prefill.markKind?.rawValue
        )
    }
}
