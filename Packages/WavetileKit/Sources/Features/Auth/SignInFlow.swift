import DesignSystem
import SwiftUI

/// Server address → Quick Connect (preferred) or username/password.
struct SignInFlow: View {
    @ObserveInjection var inject
    @Environment(\.theme) private var theme
    @State private var model: SignInModel
    @State private var showsJellyfinIntro = false

    init(app: AppModel) {
        _model = State(initialValue: SignInModel(app: app))
    }

    var body: some View {
        NavigationStack(path: $model.path) {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: theme.spacing.sm) {
                        WaveMark(isAnimating: true, width: 120) // grid-lint: allow (the sign-in lockup)
                            // Form rows clip to the section's rounded corners; keep the mark clear of them.
                            .padding(.top, theme.grid.lines(1))
                            .padding(.bottom, theme.spacing.md)
                        Text("Connect to Jellyfin")
                            .textStyle(.largeTitle)
                            .foregroundStyle(theme.palette.accent)
                            .tracking(theme.typography.displayTracking)
                        Text(model.isReauthenticating
                            ? "Enter the address you use to reach your server."
                            : "Wavetile plays music from your own Jellyfin server. Enter its address to start.")
                            .foregroundStyle(theme.palette.textSecondary)
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(.init(top: 0, leading: theme.spacing.xs, bottom: theme.spacing.sm, trailing: theme.spacing.xs))
                }

                Section {
                    TextField("music.example.com", text: $model.addressText)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit { Task { await model.connect() } }
                } header: {
                    Text("Server")
                } footer: {
                    footer
                }

                // In a footer, not a row: rows clip to the section's large corner radius.
                Section {} footer: {
                    PrimaryButton("Continue", isWorking: model.isWorking) {
                        Task { await model.connect() }
                    }
                    .disabled(model.addressText.isEmpty || model.isWorking)
                    .listRowInsets(.init())
                }
                // Someone signing in again already has a server.
                if !model.isReauthenticating {
                    Section {} footer: {
                        Button("New to Jellyfin?") { showsJellyfinIntro = true }
                            .buttonStyle(.text)
                            .frame(maxWidth: .infinity)
                            .listRowInsets(.init())
                            .accessibilityHint("Explains what Jellyfin is and how to get a server")
                    }
                }
            }
            .themedBackground()
            .navigationDestination(for: SignInModel.Route.self) { route in
                switch route {
                case .quickConnect: QuickConnectView(model: model)
                case .password: PasswordSignInView(model: model)
                }
            }
            .sheet(isPresented: $showsJellyfinIntro) { JellyfinIntroSheet() }
        }
        .enableInjection()
    }

    @ViewBuilder private var footer: some View {
        if let error = model.errorMessage {
            Label(error, glyph: .warning)
                .foregroundStyle(theme.palette.textPrimary)
        } else {
            switch model.transportWarning {
            case .insecureRemote:
                Label("HTTP over the internet would send your password and token unencrypted. Use HTTPS, or the .ts.net name on Tailscale.", glyph: .lockOpen)
                    .foregroundStyle(theme.palette.textPrimary)
            case .insecureLocal:
                Label("Unencrypted connection. OK on your home network or over Tailscale only.", glyph: .lockOpen)
            case nil:
                Text("At home, it may look like 192.168.1.5:8096.")
                    .foregroundStyle(theme.palette.textSecondary)
            }
        }
    }
}

#if DEBUG
#Preview {
    SignInFlow(app: .preview(signedIn: false))
}
#endif
