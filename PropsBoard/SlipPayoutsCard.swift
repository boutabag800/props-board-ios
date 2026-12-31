import SwiftUI

// MARK: - Dashboard: Slip Payouts
// What a slip pays for 2 to 6 picks (all of them have to hit), per unit staked. Saved with the server;
// a slip keeps the payouts in force when it was made.

@MainActor
final class SlipPayoutsModel: ObservableObject {
    static let counts = [2, 3, 4, 5, 6]

    /// the text of each field, by number of picks
    @Published var fields: [Int: String] = [:]
    /// False on a server without the leaderboard: the card is left out.
    @Published private(set) var available = true
    @Published private(set) var loaded = false
    @Published private(set) var saving = false
    @Published var notice: (text: String, ok: Bool)?

    func load() async {
        do {
            let r = try await API.shared.adminSlipPayouts()
            for n in Self.counts {
                if let v = r.mults[String(n)] { fields[n] = Fmt.num(v) }
            }
            available = true
        } catch APIError.unauthorized {
        } catch is CancellationError {
        } catch {
            if !loaded { available = false }
        }
        loaded = true
    }

    func save() async {
        var out: [String: Double] = [:]
        for n in Self.counts {
            let text = (fields[n] ?? "").trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
            guard let v = Double(text), v > 1, v <= 1000 else {
                notice = ("Each payout must be a number above 1 and at most 1000.", false)
                return
            }
            out[String(n)] = v
        }
        saving = true
        defer { saving = false }
        do {
            try await API.shared.adminSaveSlipPayouts(out)
            notice = ("Slip payouts saved.", true)
            await load()
        } catch {
            notice = (AdminModel.sentence(error), false)
        }
    }
}

struct SlipPayoutsCard: View {
    @StateObject private var model = SlipPayoutsModel()
    @FocusState private var focus: Int?

    var body: some View {
        Group {
            if model.available { card }
        }
        .task { await model.load() }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(text: "Slip Payouts")
            Text("What a slip pays for each unit staked when every pick on it hits.")
                .font(.system(size: 12)).foregroundStyle(Theme.mute)
            ForEach(SlipPayoutsModel.counts, id: \.self) { n in
                HStack {
                    Text("\(n) Picks").font(.system(size: 14)).foregroundStyle(Theme.text)
                    Spacer()
                    TextField("0", text: Binding(get: { model.fields[n] ?? "" }, set: { model.fields[n] = $0 }))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .focused($focus, equals: n)
                        .font(.system(size: 16, weight: .semibold))
                        .monospacedDigit()
                        .padding(.horizontal, 10)
                        .frame(width: 90, height: 44)
                        .background(Theme.chip, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Text("x").font(.system(size: 14)).foregroundStyle(Theme.mute)
                }
            }
            if let note = model.notice {
                Text(note.text).font(.system(size: 13, weight: .medium)).foregroundStyle(note.ok ? Theme.good : Theme.bad)
            }
            Button {
                focus = nil
                Task { await model.save() }
            } label: {
                Group {
                    if model.saving { ProgressView().tint(Theme.onAccent) } else { Text("Save").font(.system(size: 15, weight: .semibold)) }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(Theme.onAccent)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(PressStyle())
            .disabled(model.saving)
        }
        .card()
        // number pads have no key that puts the keyboard away: the Dashboard shows "Done" while one is in use
        .numberPadInUse(focus != nil)
    }
}
