import SwiftUI

// MARK: - Discord chat: decoding, text drawing and the model behind the tab
// Everything in a message comes from Discord and is untrusted: it is shown as text, and only http and
// https addresses are ever opened or loaded. See the contract, sections 5 and 6.

struct ChatChannel: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let topic: String
    /// False when this member can read the channel but not post in it.
    let send: Bool

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = c.str("id") ?? ""
        name = c.str("name") ?? ""
        topic = c.str("topic") ?? ""
        send = (try? c.decode(Bool.self, forKey: AnyKey("send"))) ?? true
    }
}

struct ChatState: Decodable {
    struct Server: Decodable {
        let id: String
        let name: String
        let icon: URL?
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            id = c.str("id") ?? ""
            name = c.str("name") ?? ""
            icon = Safe.webURL(c.str("icon"))
        }
    }

    let on: Bool
    let linked: Bool
    let member: Bool
    let muted: Bool
    let invite: URL?
    let server: Server?
    let channels: [ChatChannel]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        on = c.flag("on")
        linked = c.flag("linked")
        member = c.flag("member")
        muted = c.flag("muted")
        invite = Safe.webURL(c.str("invite"))
        server = c.obj("server")
        channels = (c.arr("channels") as [ChatChannel]).filter { !$0.id.isEmpty }
    }
}

struct ChatMessage: Decodable, Identifiable {
    struct Author {
        let id: String
        let name: String
        let avatar: URL?
        let bot: Bool
        let app: Bool
    }

    struct Reply {
        let name: String
        let text: String
    }

    struct Attachment {
        let url: URL?
        let name: String
        let isImage: Bool
        let w: Double?
        let h: Double?
        /// Bytes, when the server knows them.
        let size: Double?
    }

    struct Embed {
        let title: String?
        let text: String?
        let url: URL?
        let image: URL?
        /// The site a link preview came from, like "YouTube".
        let site: String?
    }

    /// A link button a bot put under its message.
    struct LinkButton {
        let label: String
        let url: URL
    }

    struct Reaction {
        let emoji: String
        let n: Int
    }

    let id: String
    let date: Date?
    let edited: Bool
    let author: Author
    let text: String
    let reply: Reply?
    let files: [Attachment]
    let embeds: [Embed]
    let links: [LinkButton]
    let reacts: [Reaction]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = c.str("id") ?? ""
        date = Fmt.parseISO(c.str("ts"))
        edited = c.flag("edited")
        text = c.str("text") ?? ""
        if let a = try? c.nestedContainer(keyedBy: AnyKey.self, forKey: AnyKey("author")) {
            author = Author(id: a.str("id") ?? "", name: a.str("name") ?? "Unknown", avatar: Safe.webURL(a.str("avatar")),
                            bot: a.flag("bot"), app: a.flag("app"))
        } else {
            author = Author(id: "", name: "Unknown", avatar: nil, bot: false, app: false)
        }
        if let r = try? c.nestedContainer(keyedBy: AnyKey.self, forKey: AnyKey("reply")) {
            reply = Reply(name: r.str("name") ?? "", text: r.str("text") ?? "")
        } else {
            reply = nil
        }
        files = (c.arr("files") as [FileBox]).map(\.value)
        embeds = (c.arr("embeds") as [EmbedBox]).map(\.value)
        links = (c.arr("links") as [LinkBox]).compactMap(\.value)
        reacts = (c.arr("reacts") as [ReactBox]).map(\.value).filter { !$0.emoji.isEmpty }
    }

    private struct FileBox: Decodable {
        let value: Attachment
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            let name = c.str("name") ?? ""
            let url = Safe.webURL(c.str("url"))
            value = Attachment(url: url, name: name.isEmpty ? (url?.lastPathComponent ?? "File") : name,
                               isImage: c.str("kind") == "image", w: c.num("w"), h: c.num("h"),
                               size: c.num("size").flatMap { $0 >= 0 ? $0 : nil })
        }
    }

    private struct EmbedBox: Decodable {
        let value: Embed
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            func clean(_ s: String?) -> String? { s.flatMap { $0.isEmpty ? nil : $0 } }
            value = Embed(title: clean(c.str("title")), text: clean(c.str("text")),
                          url: Safe.webURL(c.str("url")), image: Safe.webURL(c.str("image")), site: clean(c.str("site")))
        }
    }

    /// A button without an http or https address is skipped.
    private struct LinkBox: Decodable {
        let value: LinkButton?
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            guard let url = Safe.webURL(c.str("url")) else { value = nil; return }
            let label = (c.str("label") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            value = LinkButton(label: label.isEmpty ? (url.host ?? "Open Link") : label, url: url)
        }
    }

    private struct ReactBox: Decodable {
        let value: Reaction
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            value = Reaction(emoji: c.str("emoji") ?? "", n: Int(c.num("n") ?? 1))
        }
    }
}

struct ChatMessagesResponse: Decodable {
    let same: Bool
    let v: String?
    let messages: [ChatMessage]
    /// True while older messages exist before `oldest`. A page can be short, even empty, and still have more.
    let more: Bool
    /// The lowest id this answer covers; the next older page is asked for with `before=<oldest>`.
    let oldest: String?
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        same = c.flag("same")
        v = c.str("v")
        messages = c.arr("messages")
        more = c.flag("more")
        let o = c.str("oldest")
        oldest = (o?.isEmpty == false ? o : nil) ?? messages.first?.id
    }
}

struct ChatSendResponse: Decodable {
    let message: ChatMessage?
    init(from decoder: Decoder) throws {
        message = try decoder.container(keyedBy: AnyKey.self).obj("message")
    }
}

// MARK: - Text

enum ChatText {
    /// Today: "3:42 PM". Any other day: "Dec 29, 3:42 PM". Central time like the rest of the app.
    static func time(_ date: Date?) -> String {
        guard let date else { return "" }
        if Fmt.monthDay(date) == Fmt.monthDay(Date()) { return Fmt.timeOnly(date) }
        return String(Fmt.gameTime(date).dropLast(3))
    }

    /// `**bold**`, `*italic*`, `` `code` ``, masked links, `<https://…>` and web addresses are drawn; everything
    /// else stays plain text.
    static func attributed(_ text: String) -> AttributedString {
        parse(Array(text), emphasis: true)
    }

    /// Bytes as the contract writes them: "812 B", "1.2 KB", "3 MB", "1.5 GB" (1024s, one decimal, no ".0").
    static func size(_ bytes: Double?) -> String? {
        guard let bytes, bytes >= 0 else { return nil }
        if bytes < 1024 { return "\(Int(bytes)) B" }
        let units = ["KB", "MB", "GB"]
        var value = bytes / 1024
        var unit = 0
        while (value * 10).rounded() / 10 >= 1024, unit < units.count - 1 { value /= 1024; unit += 1 }
        let rounded = (value * 10).rounded() / 10
        let digits = rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
        return "\(digits) \(units[unit])"
    }

    /// `emphasis` is off inside bold and italic text, which only holds links.
    private static func parse(_ chars: [Character], emphasis: Bool) -> AttributedString {
        var out = AttributedString()
        var plain = ""
        var i = 0

        func flush() {
            if !plain.isEmpty { out += linked(plain); plain = "" }
        }
        /// The index of the next occurrence of `mark` at or after `from`, or nil.
        func find(_ mark: [Character], from: Int) -> Int? {
            guard from + mark.count <= chars.count else { return nil }
            var j = from
            while j + mark.count <= chars.count {
                if Array(chars[j..<j + mark.count]) == mark { return j }
                j += 1
            }
            return nil
        }

        while i < chars.count {
            let ch = chars[i]
            if ch == "[", let m = maskedLink(chars, at: i) {
                flush()
                var run = AttributedString(m.shown)
                run.link = m.url
                out += run
                i = m.end
            } else if ch == "<", let m = angleLink(chars, at: i) {
                flush()
                var run = AttributedString(m.url.absoluteString)
                run.link = m.url
                out += run
                i = m.end
            } else if emphasis, ch == "`", let end = find(["`"], from: i + 1), end > i + 1 {
                flush()
                var run = AttributedString(String(chars[i + 1..<end]))
                run.inlinePresentationIntent = .code
                out += run
                i = end + 1
            } else if emphasis, ch == "*", i + 1 < chars.count, chars[i + 1] == "*",
                      let end = find(["*", "*"], from: i + 2), end > i + 2 {
                flush()
                var run = parse(Array(chars[i + 2..<end]), emphasis: false)
                run.inlinePresentationIntent = .stronglyEmphasized
                out += run
                i = end + 2
            } else if emphasis, ch == "*", i + 1 < chars.count, !chars[i + 1].isWhitespace, chars[i + 1] != "*",
                      let end = find(["*"], from: i + 1), end > i + 1, !chars[end - 1].isWhitespace {
                flush()
                var run = parse(Array(chars[i + 1..<end]), emphasis: false)
                run.inlinePresentationIntent = .emphasized
                out += run
                i = end + 1
            } else {
                plain.append(ch)
                i += 1
            }
        }
        flush()
        return out
    }

    /// `[label](https://address)`, also `[label](<https://address>)`, with an optional quoted title after the
    /// address that is ignored. The label is 1 to 300 characters without square brackets or line breaks.
    /// `shown` is the label, or the real address when the label looks like a different site's address.
    private static func maskedLink(_ chars: [Character], at start: Int) -> (shown: String, url: URL, end: Int)? {
        var i = start + 1
        var label = ""
        while i < chars.count, chars[i] != "]" {
            let c = chars[i]
            if c == "[" || c == "\n" || c == "\r" || label.count >= 300 { return nil }
            label.append(c)
            i += 1
        }
        guard i < chars.count, !label.isEmpty, i + 1 < chars.count, chars[i + 1] == "(" else { return nil }
        i += 2
        var address = ""
        if i < chars.count, chars[i] == "<" {
            i += 1
            while i < chars.count, chars[i] != ">" {
                if chars[i].isWhitespace { return nil }
                address.append(chars[i])
                i += 1
            }
            guard i < chars.count else { return nil }
            i += 1
        } else {
            var depth = 0                        // an address may hold balanced brackets, like a wiki page
            while i < chars.count {
                let c = chars[i]
                if c.isWhitespace { break }
                if c == "(" { depth += 1 }
                if c == ")" { if depth == 0 { break }; depth -= 1 }
                address.append(c)
                i += 1
            }
        }
        // an optional title in quotes, then the closing bracket
        while i < chars.count, chars[i] == " " { i += 1 }
        if i < chars.count, chars[i] == "\"" || chars[i] == "'" {
            let quote = chars[i]
            i += 1
            while i < chars.count, chars[i] != quote, chars[i] != "\n" { i += 1 }
            guard i < chars.count, chars[i] == quote else { return nil }
            i += 1
            while i < chars.count, chars[i] == " " { i += 1 }
        }
        guard i < chars.count, chars[i] == ")", !address.contains(where: \.isWhitespace),
              let url = Safe.webURL(address) else { return nil }
        let shown = looksLikeOtherSite(label, url) ? url.absoluteString : label
        return (shown, url, i + 1)
    }

    /// The contract's rule for a label that "looks like a web address": all of it is an optional http:// or
    /// https://, a host of parts (letters, digits, hyphens, underscores) joined by dots whose last part is two or
    /// more letters, then nothing or one of / : ? # and anything without spaces. "v1.2" is a word, "example.com/x"
    /// an address. The website uses the same pattern.
    private static let addressLike = try? NSRegularExpression(
        pattern: "^(?:https?://)?((?:[A-Za-z0-9_-]+\\.)+[A-Za-z]{2,})(?:[/:?#]\\S*)?$", options: [.caseInsensitive])

    /// True when the label looks like a web address and its host is not the address's own host (lower case, a
    /// leading "www." dropped), so a link cannot pretend to lead somewhere else.
    private static func looksLikeOtherSite(_ label: String, _ url: URL) -> Bool {
        let text = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let ns = text as NSString
        guard let m = addressLike?.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges > 1 else { return false }
        func plainHost(_ h: String) -> String {
            let l = h.lowercased()
            return l.hasPrefix("www.") ? String(l.dropFirst(4)) : l
        }
        return plainHost(ns.substring(with: m.range(at: 1))) != plainHost(url.host ?? "")
    }

    /// `<https://address>`, drawn without the brackets.
    private static func angleLink(_ chars: [Character], at start: Int) -> (url: URL, end: Int)? {
        var i = start + 1
        var address = ""
        while i < chars.count, chars[i] != ">" {
            if chars[i].isWhitespace || chars[i] == "<" { return nil }
            address.append(chars[i])
            i += 1
        }
        guard i < chars.count, let url = Safe.webURL(address) else { return nil }
        return (url, i + 1)
    }

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// Plain text in which only addresses that start with http:// or https:// are links.
    private static func linked(_ text: String) -> AttributedString {
        var out = AttributedString(text)
        guard let detector else { return out }
        let ns = text as NSString
        for m in detector.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let shown = ns.substring(with: m.range).lowercased()
            guard shown.hasPrefix("http://") || shown.hasPrefix("https://"), let url = Safe.webURL(m.url?.absoluteString),
                  let r = Range(m.range, in: text), let lo = AttributedString.Index(r.lowerBound, within: out),
                  let hi = AttributedString.Index(r.upperBound, within: out) else { continue }
            out[lo..<hi].link = url
        }
        return out
    }
}

// MARK: - The model

@MainActor
final class ChatModel: ObservableObject {
    /// A message of this person that is on its way, or did not get through.
    struct Pending: Identifiable {
        enum Status { case queued, sending, failed }
        let id = UUID()
        let text: String
        let date = Date()
        var status = Status.queued
        var reason: String?
    }

    /// What is held for one channel.
    struct Feed {
        var messages: [ChatMessage] = []
        var v: String?
        var loaded = false
        /// Whether the answer held for the top of the list says older messages exist, and where to ask from.
        var more = false
        var cursor: String?
        var loadingOlder = false
        var pending: [Pending] = []
    }

    /// One row of the list: a message from the server, or one of the person's own that is not confirmed.
    struct Item: Identifiable {
        let id: String
        let message: ChatMessage?
        let pending: Pending?
        let authorKey: String
        let name: String
        let avatar: URL?
        let date: Date?
        var showHeader = true
    }

    /// Where the list should return to after older messages were added above it.
    struct Restore: Equatable {
        let id: String
        let n: Int
    }

    @Published private(set) var state: ChatState?
    @Published private(set) var feeds: [String: Feed] = [:]
    @Published private(set) var channelID: String?
    /// A plain sentence when the server or Discord could not be reached; the tab keeps trying.
    @Published private(set) var notice: String?
    @Published private(set) var bottomTick = 0
    @Published private(set) var restore: Restore?
    @Published private(set) var me: (id: String, name: String, avatar: URL?)?

    private let channelKey = "props.chat.channel"
    private var refreshing = false
    private var draining = false

    // MARK: State

    var channel: ChatChannel? { state?.channels.first { $0.id == channelID } }
    var feed: Feed { feeds[channelID ?? ""] ?? Feed() }

    /// True when the person can read the chosen channel.
    var ready: Bool {
        guard let s = state, s.on, s.linked, s.member, !s.channels.isEmpty, channel != nil else { return false }
        return true
    }

    func loadState() async {
        do {
            let (s, mine) = try await API.shared.chatState()
            state = s
            me = mine
            notice = nil
            if !s.channels.contains(where: { $0.id == channelID }) {
                let saved = UserDefaults.standard.string(forKey: channelKey)
                channelID = s.channels.first(where: { $0.id == saved })?.id ?? s.channels.first?.id
            }
        } catch is CancellationError {
        } catch {
            notice = Self.notice(error)
        }
    }

    func select(_ id: String) {
        guard id != channelID else { return }
        channelID = id
        UserDefaults.standard.set(id, forKey: channelKey)
        bottomTick += 1
    }

    // MARK: Reading

    /// The latest messages, or just a quick "nothing changed" when the held version is still current.
    func refresh() async {
        guard ready, !refreshing, let ch = channelID else { return }
        refreshing = true
        defer { refreshing = false }
        let have = feeds[ch]?.loaded == true ? feeds[ch]?.v : nil
        do {
            let r = try await API.shared.chatMessages(channel: ch, have: have)
            if notice != nil { notice = nil }       // assigning the same value still redraws the whole list
            guard !r.same else { return }
            apply(r, to: ch)
        } catch is CancellationError {
        } catch {
            notice = Self.notice(error)
        }
    }

    private func apply(_ r: ChatMessagesResponse, to ch: String) {
        var feed = feeds[ch] ?? Feed()
        let incoming = r.messages
        feed.v = r.v
        // the id range this answer covers runs from its oldest id up
        let cut = Self.order(r.oldest ?? incoming.first?.id ?? "")
        if !feed.loaded || (feed.messages.last.map { Self.order($0.id) < cut } ?? false) {
            // first answer, or away so long that a gap opened: start again from this one
            feed.messages = incoming
            feed.loaded = true
            feed.more = r.more
            feed.cursor = r.oldest
        } else {
            // what is in the answer replaces what was held for that range, so a deleted message drops out
            feed.messages = feed.messages.filter { Self.order($0.id) < cut } + incoming
            if feed.messages.count == incoming.count { feed.more = r.more; feed.cursor = r.oldest }
        }
        feeds[ch] = feed
    }

    /// The next older page. Short or empty pages are normal, so only `more` decides whether to go on.
    func loadOlder() async {
        guard ready, let ch = channelID, var feed = feeds[ch], feed.loaded, feed.more, !feed.loadingOlder else { return }
        feed.loadingOlder = true
        feeds[ch] = feed
        var added = false
        var anchor = feed.messages.first?.id
        var tries = 0
        do {
            while tries < 4 {
                tries += 1
                guard let f = feeds[ch], f.more, let cursor = f.cursor ?? f.messages.first?.id else { break }
                let r = try await API.shared.chatMessages(channel: ch, before: cursor)
                var g = feeds[ch] ?? f
                let held = Set(g.messages.map(\.id))
                let older = r.messages.filter { !held.contains($0.id) }
                g.messages = older + g.messages
                g.more = r.more
                g.cursor = r.oldest ?? g.cursor
                feeds[ch] = g
                if !older.isEmpty { added = true; break }
                if !r.more { break }
            }
        } catch {
            if !(error is CancellationError) { notice = Self.notice(error) }
        }
        var g = feeds[ch] ?? feed
        g.loadingOlder = false
        feeds[ch] = g
        if added, let anchor { restore = Restore(id: anchor, n: (restore?.n ?? 0) + 1) }
        anchor = nil
    }

    // MARK: Sending

    func send(_ text: String) {
        guard let ch = channelID else { return }
        var feed = feeds[ch] ?? Feed()
        feed.pending.append(Pending(text: text))
        feeds[ch] = feed
        bottomTick += 1
        drain()
    }

    func retry(_ id: UUID) {
        guard let ch = channelID, var feed = feeds[ch], let i = feed.pending.firstIndex(where: { $0.id == id }) else { return }
        feed.pending[i].status = .queued
        feed.pending[i].reason = nil
        feeds[ch] = feed
        drain()
    }

    func discard(_ id: UUID) {
        guard let ch = channelID, var feed = feeds[ch] else { return }
        feed.pending.removeAll { $0.id == id }
        feeds[ch] = feed
    }

    /// Sends the waiting messages one at a time, in order. The server allows one every 2 seconds, so a
    /// "slow" answer waits a moment and tries again before giving up.
    private func drain() {
        guard !draining else { return }
        draining = true
        Task {
            defer { draining = false }
            while let (ch, id) = nextQueued() {
                setStatus(ch, id, .sending, nil)
                guard let text = pendingText(ch, id) else { continue }
                var tries = 0
                while true {
                    do {
                        let m = try await API.shared.chatSend(channel: ch, text: text)
                        confirm(ch, id, m)
                        break
                    } catch {
                        if case APIError.http(429, _) = error, tries < 2 {
                            tries += 1
                            try? await Task.sleep(for: .seconds(2.5))
                            continue
                        }
                        setStatus(ch, id, .failed, Self.sendReason(error))
                        if case APIError.http(403, _) = error { await loadState() }
                        break
                    }
                }
            }
        }
    }

    private func nextQueued() -> (String, UUID)? {
        for (ch, feed) in feeds {
            if let p = feed.pending.first(where: { $0.status == .queued }) { return (ch, p.id) }
        }
        return nil
    }

    private func pendingText(_ ch: String, _ id: UUID) -> String? { feeds[ch]?.pending.first { $0.id == id }?.text }

    private func setStatus(_ ch: String, _ id: UUID, _ status: Pending.Status, _ reason: String?) {
        guard var feed = feeds[ch], let i = feed.pending.firstIndex(where: { $0.id == id }) else { return }
        feed.pending[i].status = status
        feed.pending[i].reason = reason
        feeds[ch] = feed
    }

    private func confirm(_ ch: String, _ id: UUID, _ message: ChatMessage?) {
        guard var feed = feeds[ch] else { return }
        feed.pending.removeAll { $0.id == id }
        if let message, !feed.messages.contains(where: { $0.id == message.id }) {
            feed.messages.append(message)
            feed.messages.sort { Self.order($0.id) < Self.order($1.id) }
        }
        feeds[ch] = feed
    }

    // MARK: Rows

    /// Messages and unconfirmed sends as one list; a row skips its header when the same person wrote the
    /// one before it less than 5 minutes earlier.
    func items() -> [Item] {
        let feed = self.feed
        var list: [Item] = feed.messages.map {
            Item(id: $0.id, message: $0, pending: nil, authorKey: $0.author.id.isEmpty ? $0.author.name : $0.author.id,
                 name: $0.author.name, avatar: $0.author.avatar, date: $0.date)
        }
        let mineKey = me?.id ?? "me"
        for p in feed.pending {
            list.append(Item(id: p.id.uuidString, message: nil, pending: p, authorKey: mineKey,
                             name: me?.name ?? "You", avatar: me?.avatar, date: p.date))
        }
        for i in list.indices where i > 0 {
            let a = list[i - 1], b = list[i]
            if a.authorKey == b.authorKey, let da = a.date, let db = b.date, db.timeIntervalSince(da) < 300, db >= da {
                list[i].showHeader = false
            }
        }
        return list
    }

    // MARK: Helpers

    /// Message ids are numbers that only grow, so they order messages. A longer id is a larger one.
    static func order(_ id: String) -> UInt64 { UInt64(id) ?? 0 }

    static func notice(_ error: Error) -> String {
        if case APIError.http(let code, let word) = error, code == 502 || word == "discord" {
            return "Discord is not answering. Trying again..."
        }
        if case APIError.unauthorized = error { return "" }
        return "Can't reach the server. Trying again..."
    }

    static func sendReason(_ error: Error) -> String? {
        guard case APIError.http(let code, let word) = error else { return nil }
        switch word {
        case "link": return "Connect Discord to chat."
        case "member": return "Join the server to chat here."
        case "muted": return "You are timed out in this server."
        case "readonly": return "You can read this channel but not post in it."
        case "channel": return "That channel is not available."
        case "slow": return "You are sending too fast."
        case "discord": return "Discord is not answering."
        case "off": return "Chat is not set up."
        default: return code == 429 ? "You are sending too fast." : nil
        }
    }
}
