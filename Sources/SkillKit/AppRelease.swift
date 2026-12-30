import Foundation

/// A newer version of this app, as published on GitHub.
public struct AppRelease: Equatable, Sendable {
    public let version: String
    public let page: URL

    /// Asks GitHub for the latest release of `repository`, written as `owner/name`. Sends nothing about this Mac.
    public static func newer(than current: String, in repository: String) async throws -> AppRelease? {
        guard repository.wholeMatch(of: /[A-Za-z0-9\-]+\/[A-Za-z0-9_.\-]+/) != nil,
            let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")
        else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("SkillShelf", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        // Nothing published yet.
        if (response as? HTTPURLResponse)?.statusCode == 404 { return nil }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try parse(data, newerThan: current)
    }

    static func parse(_ data: Data, newerThan current: String) throws -> AppRelease? {
        struct Answer: Decodable { let tag_name: String; let html_url: URL }
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        let version = answer.tag_name.replacing(/^[vV]/, with: "")
        guard version.compare(current, options: .numeric) == .orderedDescending,
            answer.html_url.scheme == "https", answer.html_url.host() == "github.com"
        else { return nil }
        return AppRelease(version: version, page: answer.html_url)
    }
}
