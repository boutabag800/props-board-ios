import SwiftUI

// MARK: - Dashboard: Discord Setup
// Tests the Discord settings saved in Cloudflare against Discord (GET /api/admin/discord/check), as the
// website's admin page does. Every sentence the card can say is in `DiscordSetupText`, in one place.

/// The server's answer. A line's `ok` is null when an earlier line failed, so it was not checked.
struct DiscordCheck: Decodable, Equatable {
    struct Line: Decodable, Equatable {
        let key: String
        let ok: Bool?
        let why: String?
        let name: String?
        let n: Int?
    }
    let ok: Bool
    let checks: [Line]
}

/// What is drawn for one line.
struct DiscordSetupRow: Equatable, Identifiable {
    let ok: Bool
    let label: String
    let sentence: String
    var id: String { label }
}

enum DiscordSetupText {
    static let intro = "Tests the Discord settings saved in Cloudflare against Discord."
    static let notRun = "The check did not run. Try again in a minute."
    static let deployNote = "A setting changed in Cloudflare takes effect with the next deploy of the site."

    static let labels = ["secret": "Client Secret", "token": "Bot Token", "server": "Server", "channels": "Channels"]
    static let swappedLabel = "Client Secret And Bot Token"
    static let mergedLabel = "Discord"

    /// Failed lines, by "key/why".
    static let failed: [String: String] = [
        "secret/token": "This holds a bot token. Copy the client secret from the OAuth2 page on Discord and save it as DISCORD_CLIENT_SECRET.",
        "secret/refused": "Discord does not accept it. On Discord's OAuth2 page press Reset Secret, copy the new secret and save it as DISCORD_CLIENT_SECRET.",
        "token/missing": "Not saved yet. Chat needs DISCORD_BOT_TOKEN and DISCORD_GUILD_ID in Cloudflare.",
        "token/secret": "This holds a client secret. Copy the token from the Bot page on Discord and save it as DISCORD_BOT_TOKEN.",
        "token/chars": "It has a space, a line break or another character that cannot be sent. Copy the token again and save it as DISCORD_BOT_TOKEN.",
        "token/refused": "Discord does not accept it. On Discord's Bot page press Reset Token, copy the new token and save it as DISCORD_BOT_TOKEN.",
        "server/id": "DISCORD_GUILD_ID is missing or is not a server ID.",
        "server/notin": "The bot is not in the server saved as DISCORD_GUILD_ID. Invite the bot to your server, or correct the ID.",
        "channels/none": "The bot cannot read any text channel yet. In Discord, give its role View Channel and Read Message History.",
    ]
    /// Failed lines of any key, by `why`.
    static let anyKey: [String: String] = [
        "limit": "Discord is limiting requests right now. Try again in a minute.",
        "reach": "Discord did not answer. Try again in a minute.",
    ]
    static let unsure = "This could not be checked. Try again in a minute."
    static let swapped = "These two are saved the wrong way around: each holds the other's value. Swap them in Cloudflare."

    static func passed(_ line: DiscordCheck.Line) -> String {
        switch line.key {
        case "secret": return "Discord accepts it for sign-in."
        case "token": return "Discord accepts it for the bot."
        case "server": return "The bot is in \(line.name ?? "the server")."
        default: return "The bot can read \(line.n ?? 0) \(line.n == 1 ? "channel" : "channels")."
        }
    }

    static func failedSentence(_ line: DiscordCheck.Line) -> String {
        let why = line.why ?? ""
        return failed[line.key + "/" + why] ?? anyKey[why] ?? unsure
    }

    /// whys after which the admin has to change a setting, so a note about the next deploy helps
    static let settingWhys: Set<String> = ["swapped", "token", "secret", "refused", "missing", "chars", "id"]
    static let mergeWhys: Set<String> = ["swapped", "limit", "reach", "unsure"]

    /// The lines to show (lines not checked are left out; a secret and a token that failed the same way
    /// become one line) and whether the deploy note goes under them.
    static func rows(_ answer: DiscordCheck) -> (rows: [DiscordSetupRow], deployNote: Bool) {
        let shown = answer.checks.filter { $0.ok != nil }
        let secret = answer.checks.first { $0.key == "secret" }, token = answer.checks.first { $0.key == "token" }
        if let s = secret, let t = token, s.ok == false, t.ok == false, let why = s.why, why == t.why, mergeWhys.contains(why) {
            let row = why == "swapped"
                ? DiscordSetupRow(ok: false, label: swappedLabel, sentence: swapped)
                : DiscordSetupRow(ok: false, label: mergedLabel, sentence: anyKey[why] ?? unsure)
            return ([row], settingWhys.contains(why))
        }
        let rows = shown.map { line in
            DiscordSetupRow(ok: line.ok == true, label: labels[line.key] ?? line.key,
                            sentence: line.ok == true ? passed(line) : failedSentence(line))
        }
        let note = shown.contains { $0.ok == false && settingWhys.contains($0.why ?? "") }
        return (rows, note)
    }
}

@MainActor
final class DiscordSetupModel: ObservableObject {
    @Published private(set) var running = false
    @Published private(set) var answer: DiscordCheck?
    /// True when the call itself failed.
    @Published private(set) var failed = false
    /// True once the card shows a result (or that the check did not run), so a reload can refresh it.
    var shown: Bool { answer != nil || failed }

    func run() async {
        guard !running else { return }
        running = true
        failed = false
        defer { running = false }
        do {
            answer = try await API.shared.adminDiscordCheck()
        } catch is CancellationError {
        } catch {
            answer = nil
            failed = true
        }
    }
}

struct DiscordSetupCard: View {
    @ObservedObject var model: DiscordSetupModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(text: "Discord Setup")
            if model.failed {
                Text(DiscordSetupText.notRun).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.bad)
            } else if model.answer == nil {
                Text(DiscordSetupText.intro).font(.system(size: 12)).foregroundStyle(Theme.mute)
            }
            if let answer = model.answer {
                let shown = DiscordSetupText.rows(answer)
                ForEach(shown.rows) { row in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: row.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(row.ok ? Theme.good : Theme.bad)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row.label).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                            Text(row.sentence)
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.mute)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(row.label), \(row.ok ? "passed" : "failed"). \(row.sentence)")
                }
                if shown.deployNote {
                    Text(DiscordSetupText.deployNote).font(.system(size: 12)).foregroundStyle(Theme.mute)
                }
            }
            Button {
                Task { await model.run() }
            } label: {
                Group {
                    if model.running { ProgressView().tint(Theme.onAccent) } else { Text("Check Setup").font(.system(size: 15, weight: .semibold)) }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(Theme.onAccent)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(PressStyle())
            .disabled(model.running)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
