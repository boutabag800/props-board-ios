import SwiftUI

// MARK: - The Discord tab
// The server's Discord chat: channel pills, messages oldest to newest, a box to write in. The text comes
// from Discord and is shown as text; only http and https addresses open or load.

private struct PollKey: Hashable {
    let active: Bool
    let visible: Bool
}

private struct ViewingImage: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

struct DiscordView: View {
    @StateObject private var model = ChatModel()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var visible = false
    @State private var draft = ""
    @State private var viewing: ViewingImage?

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                content
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    InfoButton(ref: InfoRef(key: "dcChat", ctx: InfoContext()))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if let url = discordURL {
                        Button { openURL(url) } label: {
                            Label("Open In Discord", systemImage: "arrow.up.right.square")
                                .font(.system(size: 14, weight: .semibold))
                        }
                    }
                }
            }
        }
        // links in messages: only web addresses are ever opened
        .environment(\.openURL, OpenURLAction { url in
            let scheme = url.scheme?.lowercased()
            return scheme == "http" || scheme == "https" ? .systemAction : .discarded
        })
        .onAppear { visible = true }
        .onDisappear { visible = false }
        // asks for the latest every 4 seconds, only while this tab is on screen and the app is in front,
        // and at once when either comes back
        .task(id: PollKey(active: scenePhase == .active, visible: visible)) {
            guard scenePhase == .active, visible else { return }
            await model.loadState()
            while !Task.isCancelled {
                if model.state == nil { await model.loadState() }
                await model.refresh()
                try? await Task.sleep(for: .seconds(4))
            }
        }
        .onChange(of: model.channelID) { _, _ in Task { await model.refresh() } }
        .fullScreenCover(item: $viewing) { ChatImageViewer(url: $0.url) }
    }

    /// The server's name; "Discord" when the account has no server (the real server sends none then).
    private var title: String {
        let name = model.state?.server?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? "Discord" : name
    }

    /// `https://discord.com/channels/<server id>/<channel id>`, only when both ids are plain numbers.
    private var discordURL: URL? {
        guard let server = model.state?.server, let channel = model.channel,
              !server.id.isEmpty, server.id.allSatisfy(\.isNumber), channel.id.allSatisfy(\.isNumber) else { return nil }
        return URL(string: "https://discord.com/channels/\(server.id)/\(channel.id)")
    }

    // MARK: States

    @ViewBuilder private var content: some View {
        if let state = model.state {
            if !state.linked {
                message("Connect Discord to chat.") {
                    ConnectDiscordButton { Task { await model.loadState() } }
                        .frame(maxWidth: 280)
                }
            } else if !state.member {
                message("Join the server to chat here.") {
                    if let invite = state.invite {
                        actionButton("Join Server") { openURL(invite) }
                    }
                }
            } else if state.channels.isEmpty {
                message("No channels yet.") { EmptyView() }
            } else {
                chat(state)
            }
        } else if let notice = model.notice, !notice.isEmpty {
            message(notice) { ProgressView() }
        } else {
            ProgressView().controlSize(.large)
        }
    }

    private func message<Extra: View>(_ text: String, @ViewBuilder extra: () -> Extra) -> some View {
        VStack(spacing: 14) {
            Text(text)
                .font(.body)
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            extra()
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func actionButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .padding(.horizontal, 24)
                .frame(minHeight: 44)
                .foregroundStyle(Theme.onAccent)
                .accentFill(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: Chat

    private func chat(_ state: ChatState) -> some View {
        VStack(spacing: 0) {
            pills(state.channels)
            if let notice = model.notice, !notice.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(notice).font(.footnote).foregroundStyle(Theme.mute)
                }
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(Theme.fill)
            }
            if let channel = model.channel {
                MessageList(model: model, onImage: { viewing = ViewingImage(url: $0) })
                composer(state, channel)
            } else {
                Spacer()
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func pills(_ channels: [ChatChannel]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(channels) { ch in
                    let selected = ch.id == model.channelID
                    Button { model.select(ch.id) } label: {
                        Text("# " + ch.name)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                            .foregroundStyle(selected ? Theme.onAccent : Theme.text)
                            .background(selected ? Theme.accent : Theme.fill, in: Capsule())
                            .overlay(Capsule().strokeBorder(selected ? Theme.rim : Color.clear, lineWidth: Theme.edgeWidth))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 12)
        }
        .background(Theme.bg)
    }

    @ViewBuilder private func composer(_ state: ChatState, _ channel: ChatChannel) -> some View {
        if state.muted {
            readOnly("You are timed out in this server.")
        } else if !channel.send {
            readOnly("You can read this channel but not post in it.")
        } else {
            let count = draft.count
            let blank = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            VStack(alignment: .trailing, spacing: 4) {
                if count >= 1800 {
                    Text("\(count.formatted()) / 2,000")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(count > 2000 ? Theme.bad : Theme.mute)
                }
                HStack(alignment: .bottom, spacing: 8) {
                    TextField("Message #\(channel.name)", text: $draft, axis: .vertical)
                        .lineLimit(1...5)
                        .font(.body)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .frame(minHeight: 44)
                        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .foregroundStyle(Theme.text)
                    Button {
                        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty, count <= 2000 else { return }
                        draft = ""
                        model.send(text)
                    } label: {
                        Text("Send")
                            .font(.system(size: 16, weight: .semibold))
                            .padding(.horizontal, 16)
                            .frame(minWidth: 44, minHeight: 44)
                            .foregroundStyle(Theme.onAccent)
                            .accentFill(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(blank || count > 2000)
                    .opacity(blank || count > 2000 ? 0.5 : 1)
                }
            }
            .padding(10)
            .background(Theme.panel)
        }
    }

    private func readOnly(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Theme.mute)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 56)
            .padding(.horizontal, 12)
            .background(Theme.panel)
    }
}

// MARK: - The message list

private struct LoadKey: Hashable {
    let channel: String?
    let loaded: Bool
}

private struct MessageList: View {
    @ObservedObject var model: ChatModel
    let onImage: (URL) -> Void
    @State private var atBottom = true
    @State private var showNew = false
    @State private var topArmed = false
    @State private var atTop = false

    var body: some View {
        let feed = model.feed
        let items = model.items()
        Group {
            if !feed.loaded {
                ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if items.isEmpty {
                Text("No messages yet.").font(.subheadline).foregroundStyle(Theme.mute)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                list(feed, items)
            }
        }
        // a tap on the messages, or on the empty space of a quiet channel, puts the keyboard away
        // (buttons, pictures and links inside still take their own taps)
        .contentShape(Rectangle())
        .onTapGesture { UIApplication.hideKeyboard() }
        // 0.8 seconds after a channel loads, reaching the top starts loading older messages
        .task(id: LoadKey(channel: model.channelID, loaded: feed.loaded)) {
            topArmed = false
            guard feed.loaded else { return }
            try? await Task.sleep(for: .milliseconds(800))
            topArmed = true
        }
    }

    private func list(_ feed: ChatModel.Feed, _ items: [ChatModel.Item]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                // A plain VStack, not a LazyVStack: rows differ a lot in height (pictures, cards, one-line
                // messages), and a lazy stack with its bottom anchor kept re-placing rows forever once a row
                // size changed (a picture arriving, a message arriving), freezing the screen. The pages are
                // 50 messages, and a row costs little to draw once.
                VStack(alignment: .leading, spacing: 0) {
                    if feed.more {
                        ProgressView()
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    ForEach(items) { item in
                        ChatRow(item: item, onImage: onImage, onRetry: { model.retry($0) }, onDiscard: { model.discard($0) })
                            .id(item.id)
                    }
                    Color.clear.frame(height: 8)
                        .id("bottom")
                }
                .padding(.horizontal, 12)
                // "at the bottom" is read from the scroll offset, not from whether the last row has been drawn:
                // a lazy stack draws and drops rows near the edge of the screen, and each flip of that marker
                // changed state, redrew the list and moved the marker again
                .background(EdgeWatcher { top, bottom in
                    atTop = top
                    atBottom = bottom
                })
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .overlay(alignment: .bottom) {
                if showNew {
                    Button {
                        withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                        showNew = false
                    } label: {
                        Label("New Messages", systemImage: "arrow.down")
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .foregroundStyle(Theme.onAccent)
                            .accentFill(Capsule())
                            .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 8)
                }
            }
            .onChange(of: atBottom) { _, now in
                if now { showNew = false }
            }
            // reaching the top asks for older messages (once the list has settled)
            .onChange(of: atTop) { _, now in
                if now, topArmed, feed.more { Task { await model.loadOlder() } }
            }
            .onChange(of: topArmed) { _, armed in
                if armed, atTop, feed.more { Task { await model.loadOlder() } }
            }
            // new messages: follow them when the view is at the bottom, otherwise offer the pill
            .onChange(of: items.last?.id) { old, new in
                guard old != nil, new != nil else { return }
                if atBottom {
                    proxy.scrollTo("bottom", anchor: .bottom)
                } else if items.last?.pending == nil {
                    showNew = true
                }
            }
            // the person's own message: always show it
            .onChange(of: model.bottomTick) { _, _ in
                proxy.scrollTo("bottom", anchor: .bottom)
            }
            // older messages were added above: stay on the message that was at the top
            .onChange(of: model.restore) { _, restore in
                if let restore { proxy.scrollTo(restore.id, anchor: .top) }
            }
            .onAppear {
                proxy.scrollTo("bottom", anchor: .bottom)
            }
            // the keyboard shrinks the list: when it was at the bottom, keep it there
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                guard atBottom else { return }
                Task {
                    for ms in [50, 250, 500] {
                        try? await Task.sleep(for: .milliseconds(ms))
                        proxy.scrollTo("bottom", anchor: .bottom)
                    }
                }
            }
        }
        .id(model.channelID)
    }
}

/// Tells its owner whether the scroll view it sits in is at the top and at the bottom (within 40 points),
/// and only when either changes. It reads the scroll view's offset and sizes directly, so it works the same
/// on iOS 17.
private struct EdgeWatcher: UIViewRepresentable {
    let onChange: (_ top: Bool, _ bottom: Bool) -> Void

    func makeUIView(context: Context) -> Probe { Probe(onChange) }
    func updateUIView(_ view: Probe, context: Context) { view.onChange = onChange }

    final class Probe: UIView {
        var onChange: (Bool, Bool) -> Void
        private var observers: [NSKeyValueObservation] = []
        private var last: [Bool] = []

        init(_ onChange: @escaping (Bool, Bool) -> Void) {
            self.onChange = onChange
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            observers = []
            var up = superview
            while let view = up, !(view is UIScrollView) { up = view.superview }
            guard window != nil, let scroll = up as? UIScrollView else { return }
            let check: (UIScrollView) -> Void = { [weak self] s in self?.check(s) }
            observers = [
                scroll.observe(\.contentOffset, options: [.initial]) { s, _ in check(s) },
                scroll.observe(\.contentSize) { s, _ in check(s) },
                scroll.observe(\.bounds) { s, _ in check(s) },
            ]
        }

        private func check(_ s: UIScrollView) {
            let top = s.contentOffset.y <= -s.adjustedContentInset.top + 40
            let bottom = s.contentOffset.y >= s.contentSize.height + s.adjustedContentInset.bottom - s.bounds.height - 40
            guard [top, bottom] != last else { return }
            last = [top, bottom]
            // never change state while SwiftUI is in the middle of a layout pass
            DispatchQueue.main.async { [weak self] in self?.onChange(top, bottom) }
        }
    }
}

// MARK: - One message

private struct ChatRow: View {
    let item: ChatModel.Item
    let onImage: (URL) -> Void
    let onRetry: (UUID) -> Void
    let onDiscard: (UUID) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if item.showHeader {
                AvatarView(url: item.avatar, name: item.name, size: 36)
            } else {
                Color.clear.frame(width: 36, height: 1)
            }
            VStack(alignment: .leading, spacing: 4) {
                if let m = item.message {
                    if let reply = m.reply { replyLine(reply) }
                    if item.showHeader { header(app: m.author.app, bot: m.author.bot) }
                    if !m.text.isEmpty || m.edited { text(m) }
                    ForEach(Array(m.files.enumerated()), id: \.offset) { _, f in file(f) }
                    ForEach(Array(m.embeds.enumerated()), id: \.offset) { _, e in embed(e) }
                    if !m.links.isEmpty { linkButtons(m.links) }
                    if !m.reacts.isEmpty { reactions(m.reacts) }
                } else if let p = item.pending {
                    if item.showHeader { header(app: false, bot: false) }
                    pendingBody(p)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, item.showHeader ? 12 : 2)
    }

    private func header(app: Bool, bot: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(item.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
            if bot { TagText(text: "BOT", color: Theme.link) }
            if app { TagText(text: "APP") }
            Text(ChatText.time(item.date))
                .font(.caption)
                .foregroundStyle(Theme.mute)
                .lineLimit(1)
        }
    }

    private func replyLine(_ r: ChatMessage.Reply) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "arrowshape.turn.up.left.fill").font(.system(size: 9))
            (Text(r.name).fontWeight(.semibold) + Text("  " + r.text))
                .lineLimit(1)
        }
        .font(.caption)
        .foregroundStyle(Theme.mute)
        .accessibilityElement(children: .combine)
    }

    private func text(_ m: ChatMessage) -> some View {
        var a = ChatText.attributed(m.text)
        if m.edited {
            var e = AttributedString(m.text.isEmpty ? "(edited)" : " (edited)")
            e.font = .caption
            e.foregroundColor = Theme.mute
            a += e
        }
        return Text(a)
            .font(.subheadline)
            .foregroundStyle(Theme.text)
            .tint(Theme.accent)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func file(_ f: ChatMessage.Attachment) -> some View {
        if f.isImage, let url = f.url {
            ChatPicture(url: url, aspect: aspect(f), label: "Picture \(f.name)", onOpen: { onImage(url) })
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        } else if let url = f.url {
            Link(destination: url) {
                // no wider than its icon, name and arrow need, so the three sit in the middle of the chip
                HStack(spacing: 8) {
                    Image(systemName: "doc")
                    fileName(f)
                    Image(systemName: "arrow.up.right").font(.caption)
                }
                .font(.subheadline)
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .frame(maxWidth: 300)
            .accessibilityLabel("File \(f.name)" + (ChatText.size(f.size).map { ", \($0)" } ?? ""))
            .accessibilityHint("Opens the file.")
        } else {
            Label(f.name, systemImage: "doc")
                .font(.subheadline)
                .foregroundStyle(Theme.mute)
        }
    }

    /// "picks.csv · 1.2 MB": the name gives way first when the row is short.
    private func fileName(_ f: ChatMessage.Attachment) -> some View {
        HStack(spacing: 0) {
            Text(f.name).lineLimit(1).truncationMode(.middle)
            if let size = ChatText.size(f.size) {
                Text(" · " + size).foregroundStyle(Theme.mute).lineLimit(1).fixedSize()
            }
        }
    }

    private func aspect(_ f: ChatMessage.Attachment) -> CGFloat {
        guard let w = f.w, let h = f.h, w > 0, h > 0 else { return 4 / 3 }
        return min(max(w / h, 0.4), 3)
    }

    private func embed(_ e: ChatMessage.Embed) -> some View {
        HStack(spacing: 0) {
            Rectangle().fill(Theme.accent).frame(width: 4)
            VStack(alignment: .leading, spacing: 6) {
                if let site = e.site {
                    Text(site).font(.caption2).foregroundStyle(Theme.mute)
                }
                if let title = e.title {
                    if let url = e.url {
                        Link(title, destination: url).font(.subheadline.weight(.semibold))
                    } else {
                        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                    }
                }
                if let body = e.text {
                    Text(ChatText.attributed(body)).font(.footnote).foregroundStyle(Theme.text.opacity(0.85))
                        .tint(Theme.accent)
                }
                // a card that leads somewhere but has no title to carry the link: the link comes after its text, as on the website
                if e.title == nil, let url = e.url {
                    Link(destination: url) {
                        Text("Open Link").font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44, alignment: .leading)
                    }
                }
                if let image = e.image {
                    ChatPicture(url: image, aspect: 16 / 9, label: "Picture", onOpen: { onImage(image) })
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
        }
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .frame(maxWidth: 340, alignment: .leading)
    }

    /// A bot's link buttons, in a wrapping row. Each opens its address in the browser.
    private func linkButtons(_ list: [ChatMessage.LinkButton]) -> some View {
        FlowLayout(spacing: 8) {
            ForEach(Array(list.enumerated()), id: \.offset) { _, b in
                Link(destination: b.url) {
                    HStack(spacing: 6) {
                        Text(b.label).lineLimit(2).multilineTextAlignment(.leading)
                        Image(systemName: "arrow.up.right").font(.caption2)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.link)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(Theme.fill, in: Capsule())
                    .overlay(Capsule().stroke(Theme.accent.opacity(0.5), lineWidth: 1))
                }
                .accessibilityLabel(b.label)
                .accessibilityHint("Opens a link.")
            }
        }
    }

    private func reactions(_ list: [ChatMessage.Reaction]) -> some View {
        FlowLayout(spacing: 6) {
            ForEach(Array(list.enumerated()), id: \.offset) { _, r in
                Text("\(r.emoji) \(r.n)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Theme.fill, in: Capsule())
            }
        }
    }

    @ViewBuilder private func pendingBody(_ p: ChatModel.Pending) -> some View {
        if p.status == .failed {
            Button { onRetry(p.id) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.text).font(.subheadline).foregroundStyle(Theme.bad)
                        .multilineTextAlignment(.leading)
                    Text("Not Sent. Tap To Retry.").font(.caption.weight(.semibold)).foregroundStyle(Theme.bad)
                    if let reason = p.reason { Text(reason).font(.caption).foregroundStyle(Theme.bad) }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contextMenu { Button("Remove", role: .destructive) { onDiscard(p.id) } }
        } else {
            Text(p.text)
                .font(.subheadline)
                .foregroundStyle(Theme.text)
                .opacity(0.5)
                .fixedSize(horizontal: false, vertical: true)
                .contextMenu { Button("Remove", role: .destructive) { onDiscard(p.id) } }
        }
    }
}
