import AuthenticationServices
import Foundation
import Testing
@testable import Pantessa

// The Privy adapter's pure parts. Nothing here makes Privy's client, signs in, signs or
// sends: `PrivyWallet()` is only ever asked to refuse.

struct PrivyWalletTests {
    // MARK: The amount a transaction carries

    @Test func decimalWeiBecomesAHexQuantity() {
        #expect(WalletQuantity.hex("0") == "0x0")
        #expect(WalletQuantity.hex("15") == "0xf")
        #expect(WalletQuantity.hex("16") == "0x10")
        #expect(WalletQuantity.hex("255") == "0xff")
        // 0.001 ETH, as the send screen writes it.
        #expect(WalletQuantity.hex("1000000000000000") == "0x38d7ea4c68000")
        // 1 ETH.
        #expect(WalletQuantity.hex("1000000000000000000") == "0xde0b6b3a7640000")
    }

    @Test func anAmountLargerThanAnIntStillConverts() {
        // 100 ETH: more wei than Int64 holds.
        #expect(WalletQuantity.hex("100000000000000000000") == "0x56bc75e2d63100000")
        // The largest 256-bit number.
        let max = "115792089237316195423570985008687907853269984665640564039457584007913129639935"
        #expect(WalletQuantity.hex(max) == "0x" + String(repeating: "f", count: 64))
    }

    @Test func leadingZerosAreDropped() {
        #expect(WalletQuantity.hex("000") == "0x0")
        #expect(WalletQuantity.hex("0010") == "0xa")
        #expect(WalletQuantity.hex("0x0") == "0x0")
        #expect(WalletQuantity.hex("0x00") == "0x0")
        #expect(WalletQuantity.hex("0x00DE0B") == "0xde0b")
    }

    @Test func hexPassesThroughInLowercase() {
        #expect(WalletQuantity.hex("0x38D7EA4C68000") == "0x38d7ea4c68000")
        #expect(WalletQuantity.hex("0X10") == "0x10")
    }

    @Test func anythingThatIsNotANumberIsRefused() {
        #expect(WalletQuantity.hex("") == nil)
        #expect(WalletQuantity.hex("0x") == nil)
        #expect(WalletQuantity.hex("1.5") == nil)
        #expect(WalletQuantity.hex("-1") == nil)
        #expect(WalletQuantity.hex("1e18") == nil)
        #expect(WalletQuantity.hex("0xzz") == nil)
        #expect(WalletQuantity.hex("12 34") == nil)
        // Digits from another script are not ASCII digits.
        #expect(WalletQuantity.hex("١٢٣") == nil)
        // Longer than a 256-bit number can be.
        #expect(WalletQuantity.hex(String(repeating: "9", count: 79)) == nil)
        #expect(WalletQuantity.hex("0x" + String(repeating: "f", count: 65)) == nil)
    }

    // MARK: New or existing

    @Test func anAccountMadeJustNowIsNew() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(PrivyWallet.isNew(now.addingTimeInterval(-5), now: now))
        #expect(!PrivyWallet.isNew(now.addingTimeInterval(-3600), now: now))
        #expect(!PrivyWallet.isNew(nil, now: now))
        // A date in the future is not "new".
        #expect(!PrivyWallet.isNew(now.addingTimeInterval(60), now: now))
    }

    // MARK: Errors

    @Test func aClosedSheetIsACancelNotAnError() {
        let web = ASWebAuthenticationSessionError(.canceledLogin)
        guard case .cancelled = PrivyWallet.translate(web) else {
            Issue.record("a closed Google sheet must be .cancelled")
            return
        }
        let apple = ASAuthorizationError(.canceled)
        guard case .cancelled = PrivyWallet.translate(apple) else {
            Issue.record("a closed Apple sheet must be .cancelled")
            return
        }
        #expect(WalletProblem.from(PrivyWallet.translate(apple), during: .oauth).kind == .cancelled)
    }

    @Test func ourOwnErrorsPassThroughUnchanged() {
        #expect(PrivyWallet.translate(WalletSDKError.notSignedIn("x")) == .notSignedIn("x"))
    }

    @Test func anUnknownErrorKeepsItsWords() {
        let error = NSError(domain: "test", code: 7, userInfo: [NSLocalizedDescriptionKey: "something odd"])
        #expect(PrivyWallet.translate(error) == .other("test 7: something odd"))
    }

    // MARK: Not set up

    /// Without both identifiers nothing from Privy is made: the wallet says it could not start.
    @Test func withoutItsIdentifiersTheAdapterRefusesToStart() {
        guard !PrivyWallet.isConfigured else { return }
        do {
            _ = try PrivyWallet()
            Issue.record("PrivyWallet() must throw while the app ID is not set")
        } catch let error as WalletSDKError {
            guard case .notInitialized = error else {
                Issue.record("expected .notInitialized, got \(error)")
                return
            }
            #expect(WalletProblem.from(error, during: .start).kind == .sdkStart)
        } catch {
            Issue.record("expected a WalletSDKError, got \(error)")
        }
    }
}
