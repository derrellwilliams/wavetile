import Foundation
import Testing
@testable import Features

@MainActor
struct SignInMessageTests {
    /// Raw system text never reaches the sign-in screen.
    @Test(arguments: [
        URLError.Code.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .timedOut,
        .secureConnectionFailed, .serverCertificateUntrusted, .networkConnectionLost,
    ], [true, false])
    func connectionErrorsArePlain(code: URLError.Code, isLocal: Bool) {
        let error = URLError(code)
        let message = SignInModel.message(for: error, isLocal: isLocal)
        #expect(message != error.localizedDescription)
        #expect(message.hasPrefix("Can't") || message.hasPrefix("Your iPhone is offline"))
    }

    /// iOS reports a home address as offline when Local Network access is off.
    @Test func offlineOnAHomeAddressPointsToLocalNetwork() {
        let error = URLError(.notConnectedToInternet)
        #expect(SignInModel.message(for: error, isLocal: true).contains("Local Network"))
        #expect(!SignInModel.message(for: error, isLocal: false).contains("Local Network"))
    }

    @Test func anUnreachableHomeServerMentionsWiFi() {
        #expect(SignInModel.message(for: URLError(.timedOut), isLocal: true).contains("same Wi-Fi"))
        #expect(!SignInModel.message(for: URLError(.timedOut), isLocal: false).contains("Wi-Fi"))
    }

    @Test func anUnknownErrorUsesTheFallback() {
        struct Unknown: Error {}
        #expect(SignInModel.message(for: Unknown(), fallback: "No server") == "No server")
        #expect(SignInModel.message(for: Unknown()) == "Sign in failed. Check your details and try again.")
    }
}
