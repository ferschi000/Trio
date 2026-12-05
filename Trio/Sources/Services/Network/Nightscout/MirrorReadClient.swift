import Foundation

/// Development-only transport foundation. No pump integration or live UI.
final class MirrorReadClient: NSObject, URLSessionTaskDelegate {
    enum Failure: Error {
        case invalidEndpoint
        case invalidToken
        case invalidResponse
    }

    private let baseURL: URL
    private let token: String

    init(baseURL: URL, token: String) throws {
        guard let components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false),
              components.scheme == "https", components.host != nil,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              components.path.isEmpty || components.path == "/" else {
            throw Failure.invalidEndpoint
        }
        guard !token.isEmpty, token.utf8.count <= 512,
              token.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw Failure.invalidToken
        }
        self.baseURL = baseURL
        self.token = token
        super.init()
    }

    // Never forward credentials through a redirect.
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }

    private enum Endpoint: String {
        case status = "status.json"
        case deviceStatus = "devicestatus.json"
        case entries = "entries.json"
        case treatments = "treatments.json"
        case profile = "profile.json"
    }

    private func read(_ endpoint: Endpoint) async throws -> Data {
        try Task.checkCancellation()
        let url = baseURL.appendingPathComponent("api").appendingPathComponent("v1")
            .appendingPathComponent(endpoint.rawValue)
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw Failure.invalidEndpoint
        }
        var items = [URLQueryItem(name: "token", value: token)]
        switch endpoint {
        case .status, .profile: break
        case .deviceStatus: items.append(URLQueryItem(name: "count", value: "1"))
        case .entries: items.append(URLQueryItem(name: "count", value: "288"))
        case .treatments: items.append(URLQueryItem(name: "count", value: "1000"))
        }
        if endpoint == .entries || endpoint == .treatments {
            let formatter = ISO8601DateFormatter()
            let cutoff = Date().addingTimeInterval(-86_400)
            if endpoint == .entries {
                items.append(URLQueryItem(name: "find[date][$gte]", value: String(Int64(cutoff.timeIntervalSince1970 * 1000))))
            } else {
                items.append(URLQueryItem(name: "find[created_at][$gte]", value: formatter.string(from: cutoff)))
            }
        }
        components.queryItems = items
        guard let requestURL = components.url else { throw Failure.invalidEndpoint }
        var request = URLRequest(url: requestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.httpShouldSetCookies = false
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        // Do not expose underlying transport errors, which may contain the token URL.
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.mimeType == "application/json", data.count <= 2_000_000 else {
                throw Failure.invalidResponse
            }
            return data
        } catch {
            throw Failure.invalidResponse
        }
    }

    /// Returns only a validated device-status snapshot, not an activation decision.
    func fetchValidatedSnapshot() async throws -> MirrorCompatibility.Snapshot {
        let status = try await read(.status)
        let device = try await read(.deviceStatus)
        return try MirrorCompatibility.validate(
            statusData: status,
            deviceData: device,
            approved: MirrorCompatibility.initialVersions,
            now: Date()
        )
    }

    struct DisplaySnapshot {
        let device: MirrorCompatibility.Snapshot
        let glucose: [MirrorGlucoseHistory.Entry]
        let treatments: [MirrorTreatmentHistory.Entry]
        let profile: MirrorProfile.Profile
        let fetchedAt: Date
    }

    /// Development-only aggregate; not an authorization to activate mirror mode.
    func fetchDisplaySnapshot() async throws -> DisplaySnapshot {
        let status = try await read(.status)
        let device = try await read(.deviceStatus)
        let glucose = try await read(.entries)
        let treatments = try await read(.treatments)
        let profile = try await read(.profile)
        let now = Date()
        return try DisplaySnapshot(
            device: MirrorCompatibility.validate(statusData: status, deviceData: device,
                approved: MirrorCompatibility.initialVersions, now: now),
            glucose: MirrorGlucoseHistory.decode(glucose, now: now),
            treatments: MirrorTreatmentHistory.decode(treatments, now: now),
            profile: MirrorProfile.decode(profile, now: now),
            fetchedAt: now
        )
    }
}
