import SwiftUI

/// Shown once right after a password sign-in of an account that has no Discord yet.
struct ConnectOfferSheet: View {
    @EnvironmentObject private var session: Session

    var body: some View {
        VStack(spacing: 16) {
            Text("Sign In Either Way")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 24)
            Text("Connect your Discord account to this account. After that you can sign in with Discord or with your password, and your picks stay the same.")
                .font(.system(size: 15))
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            ConnectDiscordButton { session.offerLink = false }
            Button("Not Now") { session.offerLink = false }
                .font(.system(size: 16))
                .frame(minHeight: 44)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity)
        .background(Theme.bg.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
