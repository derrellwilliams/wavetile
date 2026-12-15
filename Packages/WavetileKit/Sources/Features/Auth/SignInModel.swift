import Foundation
import JellyfinKit
import Observation

@Observable
final class SignInModel {
    enum Route: Hashable {
        case quickConnect
        case password
    }

    var addressText = ""
    var path: [Route] = []
    private(set) var server: AuthService.ServerInfo?
    private(set) var isWorking = false
    private(set) var quickConnectCode: String?
    var errorMessage: String?
    /// Opened over a signed-in account whose session expired, not as the first screen.
    let isReauthenticating: Bool

    private let app: AppModel
    private let authorizationID: UUID
    private var quickConnectTask: Task<Void, Never>?

    init(app: AppModel) {
        self.app = app
        self.authorizationID = app.authorizationID
        if case let .signedIn(current) = app.phase {
            addressText = current.session.serverURL.absoluteString
            isReauthenticating = true
        } else {
            isReauthenticating = false
        }
    }

    var transportWarning: ServerAddress.TransportWarning? {
        (try? ServerAddress(addressText))?.transportWarning
    }

    func connect() async {
        errorMessage = nil
        isWorking = true
        defer { isWorking = false }
        do {
            var lastError: (any Error)?
            for address in try ServerAddress.candidates(for: addressText) {
                do {
                    let info = try await app.auth.validate(address)
                    // Signing in again: the password only goes to the server this account is on.
                    if case let .signedIn(current) = app.phase,
                       !ServerIdentity.isSameServer(info.id, current.session.serverID) {
                        throw AppModel.ReauthenticationError.wrongAccount
                    }
                    server = info
                    // Show what actually connected so the HTTP warning reflects reality.
                    addressText = address.url.absoluteString
                    path = [info.isQuickConnectEnabled ? .quickConnect : .password]
                    return
                } catch let error as URLError {
                    lastError = error  // Wrong scheme/port shows up as a transport error; try the next one.
                }
            }
            if let lastError { throw lastError }
        } catch {
            // Anything else here is a website or proxy answering in Jellyfin's place (a 404, a 502).
            errorMessage = Self.message(
                for: error,
                isLocal: (try? ServerAddress(addressText))?.isLocalNetwork ?? false,
                fallback: "No Jellyfin server answered at that address. Check it and try again."
            )
        }
    }

    func startQuickConnect() {
        guard let server else { return }
        quickConnectTask?.cancel()
        quickConnectCode = nil
        errorMessage = nil
        quickConnectTask = Task {
            do {
                for try await event in app.auth.quickConnect(server) {
                    switch event {
                    case let .code(code):
                        quickConnectCode = code
                    case let .signedIn(session, token):
                        try Task.checkCancellation()
                        try completeSignIn(session, token: token)
                    }
                }
            } catch is CancellationError {
            } catch {
                errorMessage = Self.message(for: error)
            }
        }
    }

    func stopQuickConnect() {
        quickConnectTask?.cancel()
        quickConnectTask = nil
    }

    func signIn(username: String, password: String) async {
        guard let server else { return }
        errorMessage = nil
        isWorking = true
        defer { isWorking = false }
        do {
            let (session, token) = try await app.auth.signIn(server, username: username, password: password)
            try Task.checkCancellation()
            try completeSignIn(session, token: token)
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    private func completeSignIn(_ session: ServerSession, token: String) throws {
        // Ignore a sign-in response after sign-out or another account became active.
        guard authorizationID == app.authorizationID else { throw CancellationError() }
        try app.didSignIn(session, token: token)
    }

    /// `isLocal`: the address is on the home network, where iOS's Local Network permission applies.
    static func message(
        for error: any Error,
        isLocal: Bool = false,
        fallback: String = "Sign in failed. Check your details and try again."
    ) -> String {
        switch error {
        case AppModel.ReauthenticationError.wrongAccount:
            "Sign in to the same server and account to keep your downloads. To switch accounts, close this sheet and sign out in Settings."
        case ServerAddress.InputError.empty: "Enter your server address."
        case ServerAddress.InputError.invalid: "That doesn't look like a valid address."
        case AuthService.AuthError.notAJellyfinServer: "No Jellyfin server found at that address."
        case AuthService.AuthError.setupIncomplete: "Finish setting up this server in a browser first."
        case AuthService.AuthError.quickConnectDisabled: "Quick Connect is turned off on this server."
        case AuthService.AuthError.insecureTransport:
            "This server uses plain HTTP over the internet. Use an HTTPS address, or its .ts.net name on Tailscale."
        case let error as URLError where error.code == .appTransportSecurityRequiresSecureConnection:
            "This server uses plain HTTP over the internet. Use an HTTPS address."
        case let error as URLError: message(for: error, isLocal: isLocal)
        case is StorageUnavailable: "Wavetile couldn't set up your library. Free up some storage and try again."
        default: fallback
        }
    }

    private static func message(for error: URLError, isLocal: Bool) -> String {
        switch error.code {
        // iOS also reports "offline" for a home address when Local Network access is off.
        case .notConnectedToInternet where isLocal:
            "Can't reach your home network. Check your Wi-Fi, and that Wavetile is on in Settings → Privacy & Security → Local Network."
        case .notConnectedToInternet, .dataNotAllowed:
            "Your iPhone is offline. Connect to the internet and try again."
        case .cannotFindHost, .dnsLookupFailed:
            "Can't find that address. Check the spelling."
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot:
            "Can't connect securely to that server. Check the address and the server's HTTPS certificate."
        default:
            isLocal
                ? "Can't reach that server. Check that it's running and you're on the same Wi-Fi."
                : "Can't reach that server. Check the address and that the server is running."
        }
    }
}
