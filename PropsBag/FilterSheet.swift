import SwiftUI

/// Every filter from the web board's filter bar and its settings sheet, in one place.
struct FilterSheet: View {
    @EnvironmentObject private var board: BoardModel
    @Environment(\.dismiss) private var dismiss
    @State private var askName = false
    @State private var newName = ""
    @State private var saveError: String?
    /// The number row being edited, by its title.
    @FocusState private var numberBox: String?

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    sideSection
                    hitRateSection
                    gameSection
                    lineSection
                    oddsSection
                    savedSection
                    Section {
                        Button("Reset Filters", role: .destructive) { board.resetFilters() }
                            .foregroundStyle(Theme.bad)
                    }
                }
                // the rows are the color of the app's cards instead of the system's white
                .listRowBackground(Theme.panel)
            }
            // the sheet stands on the app's page instead of the system's gray
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .themeInk()
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Show Props") { dismiss() }
                }
            }
            // the number rows are number pads, which have no key that puts the keyboard away
            .numberPadInUse(numberBox != nil)
            .keyboardDoneBar()
            .alert("Name This Filter Set", isPresented: $askName) {
                TextField("Name", text: $newName)
                Button("Save") {
                    Task { saveError = await board.savePreset(newName) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Using a name you already have replaces it.")
            }
        }
    }

    private func numberRow(_ title: String, _ text: Binding<String>, _ placeholder: String, signed: Bool = false) -> some View {
        HStack {
            Text(title)
            Spacer()
            // the hint is the theme's softer brown, not the system's gray
            TextField(title, text: text, prompt: Text(placeholder).foregroundStyle(Theme.mute))
                .keyboardType(signed ? .numbersAndPunctuation : .decimalPad)
                .focused($numberBox, equals: title)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 150)
        }
    }

    private var sideSection: some View {
        Section {
            Picker("Side", selection: $board.filters.sideMode) {
                Text("Over").tag("over")
                Text("Under").tag("under")
                Text("Stronger").tag("both")
                Text("Both").tag("ou")
            }
            .pickerStyle(.segmented)
        } header: {
            Text("Side").foregroundStyle(Theme.mute)
        } footer: {
            Text("Under shows the Under hit rate and Under odds. Stronger shows whichever side has hit more often in the window below. Both shows the Over and the Under for every prop.").foregroundStyle(Theme.mute)
        }
    }

    private var hitRateSection: some View {
        Group {
            Section {
                Picker("Window", selection: $board.filters.window) {
                    ForEach(FilterState.windows, id: \.self) { w in
                        Text(FilterState.windowLabels[w] ?? w).tag(w)
                    }
                }
                .pickerStyle(.segmented)
                numberRow("At Least %", $board.filters.windowMin, "no limit")
                numberRow("At Most %", $board.filters.windowMax, "no limit")
            } header: {
                Text("Hit Rate").foregroundStyle(Theme.mute)
            } footer: {
                Text("Applies to the side shown. The upper limit is applied to the props already loaded.").foregroundStyle(Theme.mute)
            }
            Section {
                numberRow("L5 %", $board.filters.minL5, "any")
                numberRow("L10 %", $board.filters.minL10, "any")
                numberRow("L20 %", $board.filters.minL20, "any")
                numberRow("Season %", $board.filters.minSeason, "any")
            } header: {
                Text("Minimum Over Hit Rate").foregroundStyle(Theme.mute)
            }
        }
    }

    private var gameSection: some View {
        Section {
            Picker("Day", selection: $board.filters.day) {
                Text("All").tag("")
                ForEach(board.dayOptions, id: \.value) { d in Text(d.label).tag(d.value) }
            }
            Picker("Book", selection: $board.filters.book) {
                Text("All").tag("")
                ForEach(board.meta.books, id: \.self) { b in Text(Books.name(b)).tag(b) }
            }
            Picker("Team", selection: $board.filters.team) {
                Text("All").tag("")
                ForEach(board.teamOptions, id: \.self) { t in Text(t).tag(t) }
            }
            if !board.positionOptions.isEmpty {
                Picker("Position", selection: $board.filters.pos) {
                    Text("All").tag("")
                    ForEach(board.positionOptions, id: \.self) { p in Text(p).tag(p) }
                }
            }
            Picker("Lines", selection: $board.filters.lines) {
                Text("All Lines").tag("")
                Text("Main Lines Only").tag("main")
                Text("Alternate Lines Only").tag("alt")
            }
        } header: {
            Text("Game").foregroundStyle(Theme.mute)
        }
    }

    private var lineSection: some View {
        Section {
            numberRow("From", $board.filters.minLine, "e.g. 0.5")
            numberRow("To", $board.filters.maxLine, "e.g. 20.5")
        } header: {
            Text("Line").foregroundStyle(Theme.mute)
        } footer: {
            Text("Filters on the line itself, so you can keep the short props without going through odds.").foregroundStyle(Theme.mute)
        }
    }

    private var oddsSection: some View {
        Group {
            Section {
                numberRow("Min Odds", $board.filters.oddsMin, "e.g. -200", signed: true)
                numberRow("Max Odds", $board.filters.oddsMax, "e.g. +150", signed: true)
            } header: {
                Text("Odds").foregroundStyle(Theme.mute)
            } footer: {
                Text("American odds. Matches if any sportsbook offers odds in this range.").foregroundStyle(Theme.mute)
            }
            Section {
                numberRow("Minimum", $board.filters.formMin, "e.g. 1")
            } header: {
                Text("Recent Form").foregroundStyle(Theme.mute)
            } footer: {
                Text("How far the last-5 average sits past the line, in standard deviations of that player's own last 10. Lines under 6 are skipped. The market often moves on this, so treat it as a shortlist.").foregroundStyle(Theme.mute)
            }
        }
    }

    private var savedSection: some View {
        Section {
            Picker("Saved Set", selection: Binding(get: { board.presetName }, set: { board.applyPreset($0) })) {
                Text("None Selected").tag("")
                ForEach(board.presets) { p in Text(p.name).tag(p.name) }
            }
            if let p = board.presets.first(where: { $0.name == board.presetName }) {
                Text(FilterState.describe(preset: p.data).joined(separator: " · "))
                    .font(.footnote)
                    .foregroundStyle(Theme.mute)
                Button("Delete \u{201C}\(p.name)\u{201D}", role: .destructive) {
                    Task { await board.deletePreset(p.name) }
                }
                .foregroundStyle(Theme.bad)
            }
            Button("Save These Filters…") {
                newName = board.presetName
                saveError = nil
                askName = true
            }
            // a button drawn as plain words keeps the link color (the sheet's own ink would take it over)
            .foregroundStyle(Theme.link)
            if let saveError {
                Text(saveError).font(.footnote).foregroundStyle(Theme.bad)
            }
        } header: {
            Text("Saved Filters").foregroundStyle(Theme.mute)
        } footer: {
            Text("Saved sets are stored with your account, so they also appear on the website.").foregroundStyle(Theme.mute)
        }
    }
}
