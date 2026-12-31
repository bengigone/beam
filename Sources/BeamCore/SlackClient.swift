import Foundation

public actor SlackClient {
    private struct ChannelEntry {
        let id: String
        let name: String
        let isIM: Bool
        let userId: String?
    }

    private var cachedToken: String?
    private var channelsByName: [String: ChannelEntry] = [:]
    private var userNamesById: [String: String] = [:]
    private var cacheLoadedAt: Date?

    public init() {}

    public func fetchRecentMessages(
        channelQuery: String,
        token: String,
        limit: Int = 6
    ) async throws -> [SlackRecentMessage] {
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanToken.isEmpty else { return [] }

        try await ensureDirectoryLoaded(token: cleanToken)

        let normalized = normalizeLookupKey(channelQuery)
        guard let channel = findChannel(normalized: normalized) else {
            return []
        }

        let history = try await apiGet(
            path: "conversations.history",
            query: [
                URLQueryItem(name: "channel", value: channel.id),
                URLQueryItem(name: "limit", value: String(limit)),
            ],
            token: cleanToken
        )

        guard let rawMessages = history["messages"] as? [[String: Any]] else {
            return []
        }

        var results: [SlackRecentMessage] = []
        for msg in rawMessages {
            guard let ts = msg["ts"] as? String else { continue }
            let rawText = (msg["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawText.isEmpty else { continue }

            let userId = msg["user"] as? String
            let author = resolveAuthorName(userId: userId, fallback: msg["username"] as? String)
            let cleanedText = replaceUserMentions(in: rawText)
            let permalink = await fetchPermalink(channelId: channel.id, ts: ts, token: cleanToken)
            let date = Double(ts).map { Date(timeIntervalSince1970: $0) }

            results.append(
                SlackRecentMessage(
                    ts: ts,
                    channelId: channel.id,
                    channelName: channel.isIM ? channel.name : "#\(channel.name)",
                    author: author,
                    text: cleanedText,
                    permalink: permalink,
                    date: date
                )
            )
        }
        return results
    }

    private func ensureDirectoryLoaded(token: String) async throws {
        let cacheFresh = cachedToken == token &&
            cacheLoadedAt.map { Date().timeIntervalSince($0) < 300 } == true &&
            !channelsByName.isEmpty
        if cacheFresh { return }

        cachedToken = token
        channelsByName = [:]
        userNamesById = [:]

        // Load users first so IM channels can map user IDs to display names.
        if let usersResponse = try? await apiGet(
            path: "users.list",
            query: [URLQueryItem(name: "limit", value: "500")],
            token: token
        ), let members = usersResponse["members"] as? [[String: Any]] {
            for member in members {
                guard let id = member["id"] as? String else { continue }
                let profile = member["profile"] as? [String: Any]
                let display = (profile?["display_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let real = (profile?["real_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let handle = (member["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let bestName = [real, display, handle].compactMap { $0 }.first(where: { !$0.isEmpty }) ?? id
                userNamesById[id] = bestName
            }
        }

        let convResponse = try await apiGet(
            path: "conversations.list",
            query: [
                URLQueryItem(name: "types", value: "public_channel,private_channel,im,mpim"),
                URLQueryItem(name: "exclude_archived", value: "true"),
                URLQueryItem(name: "limit", value: "500"),
            ],
            token: token
        )

        if let channels = convResponse["channels"] as? [[String: Any]] {
            for ch in channels {
                guard let id = ch["id"] as? String else { continue }
                let isIM = (ch["is_im"] as? Bool) ?? false
                if isIM, let userId = ch["user"] as? String {
                    let displayName = userNamesById[userId] ?? userId
                    let entry = ChannelEntry(id: id, name: displayName, isIM: true, userId: userId)
                    channelsByName[normalizeLookupKey(displayName)] = entry
                    if let firstWord = displayName.split(separator: " ").first {
                        let key = normalizeLookupKey(String(firstWord))
                        if channelsByName[key] == nil {
                            channelsByName[key] = entry
                        }
                    }
                } else if let name = ch["name"] as? String {
                    let entry = ChannelEntry(id: id, name: name, isIM: false, userId: nil)
                    channelsByName[normalizeLookupKey(name)] = entry
                }
            }
        }

        cacheLoadedAt = Date()
    }

    private func findChannel(normalized: String) -> ChannelEntry? {
        if let exact = channelsByName[normalized] {
            return exact
        }
        return channelsByName.first(where: { $0.key.contains(normalized) || normalized.contains($0.key) })?.value
    }

    private func resolveAuthorName(userId: String?, fallback: String?) -> String {
        if let userId, let name = userNamesById[userId] {
            return name
        }
        if let fallback, !fallback.isEmpty {
            return fallback
        }
        return userId ?? "Someone"
    }

    private func replaceUserMentions(in text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"<@(U[A-Z0-9]+)>"#) else {
            return text
        }
        var output = text
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)).reversed()
        for match in matches {
            guard match.numberOfRanges >= 2,
                  let fullRange = Range(match.range(at: 0), in: output),
                  let idRange = Range(match.range(at: 1), in: output) else { continue }
            let id = String(output[idRange])
            if let name = userNamesById[id] {
                output.replaceSubrange(fullRange, with: "@\(name)")
            }
        }
        return output
    }

    private func fetchPermalink(channelId: String, ts: String, token: String) async -> String? {
        guard let response = try? await apiGet(
            path: "chat.getPermalink",
            query: [
                URLQueryItem(name: "channel", value: channelId),
                URLQueryItem(name: "message_ts", value: ts),
            ],
            token: token
        ) else {
            return nil
        }
        return response["permalink"] as? String
    }

    private func apiGet(path: String, query: [URLQueryItem], token: String) async throws -> [String: Any] {
        var components = URLComponents(string: "https://slack.com/api/\(path)")!
        components.queryItems = query
        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 6

        let (data, _) = try await URLSession.shared.data(for: request)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "SlackClient", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid Slack API response."])
        }
        if let ok = obj["ok"] as? Bool, !ok {
            let err = obj["error"] as? String ?? "unknown_error"
            throw NSError(domain: "SlackClient", code: -2, userInfo: [NSLocalizedDescriptionKey: "Slack API error: \(err)"])
        }
        return obj
    }

    private func normalizeLookupKey(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#@"))
            .lowercased()
    }
}
