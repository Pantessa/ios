import Foundation
import Security
import Testing
import UIKit
@testable import Pantessa

// Lane fix2 (verify N1 / B5): start-up clears the saved identity only when the
// Keychain says the item does not exist.

final class ResultVault: CredentialVault {
    var result: VaultRead
    init(_ result: VaultRead) { self.result = result }
    func read() -> String? { if case .found(let s) = result { return s }; return nil }
    func readResult() -> VaultRead { result }
    func save(_ secret: String) -> Bool { result = .found(secret); return true }
    func delete() { result = .notFound }
}

@MainActor @Suite struct Fix2VaultReadTests {
    static let token = "yfa_" + String(repeating: "ab", count: 32)

    private func savedDefaults() -> UserDefaults {
        let d = UserDefaults(suiteName: "fix2-vault-\(UUID().uuidString)")!
        d.set("0x7eCA937acC3E65a7f12bF50dBA2015E551Ab261c", forKey: "account.address")
        d.set("signedIn", forKey: "account.method")
        d.set("Nate's iPhone", forKey: "account.deviceName")
        return d
    }

    @Test func notFoundClearsTheSavedIdentity() {
        let d = savedDefaults()
        let account = Account(vault: ResultVault(.notFound), defaults: d)
        #expect(!account.isConnected)
        #expect(d.string(forKey: "account.address") == nil)
        #expect(d.string(forKey: "account.method") == nil)
        #expect(d.string(forKey: "account.deviceName") == nil)
    }

    @Test(arguments: [errSecInteractionNotAllowed, errSecAuthFailed, errSecNotAvailable, OSStatus(-1)])
    func aFailedReadKeepsTheSavedIdentity(status: OSStatus) {
        let d = savedDefaults()
        let vault = ResultVault(.unavailable(status))
        _ = Account(vault: vault, defaults: d)
        #expect(d.string(forKey: "account.address") == "0x7eCA937acC3E65a7f12bF50dBA2015E551Ab261c")
        #expect(d.string(forKey: "account.method") == "signedIn")
        #expect(d.string(forKey: "account.deviceName") == "Nate's iPhone")
        #expect(vault.result == .unavailable(status), "nothing deleted from the vault")
    }

    @Test func afterUnlockTheConnectionIsReadAgain() {
        let d = savedDefaults()
        let vault = ResultVault(.unavailable(errSecInteractionNotAllowed))
        let account = Account(vault: vault, defaults: d)
        #expect(!account.isConnected)
        vault.result = .found(Self.token)
        NotificationCenter.default.post(name: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil)
        #expect(account.isConnected)
        #expect(account.address == "0x7eCA937acC3E65a7f12bF50dBA2015E551Ab261c")
    }

    @Test func memoryVaultKeepsTodaysBehaviour() {
        #expect(MemoryVault().readResult() == .notFound)
        #expect(MemoryVault("x").readResult() == .found("x"))
    }
}
