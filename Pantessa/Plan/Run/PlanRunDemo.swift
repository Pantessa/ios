#if DEBUG
import Foundation

// Squad ios-plan (2026-12-15), lane run. DEBUG ONLY, compiled out of Release.
//
// A stand-in wallet (`Features.walletStandIn`: every simulator launch without `-wallet YES`,
// and `-walletPreview ready|mfa|signedout`) signs nothing and no receipt will ever come for
// it. So that a plan still finishes on screen, a stand-in launch runs the REAL runner and
// the REAL door (`SendGuard.confirm`, `SendGuard.issue`: every step is read back through the
// recipes) on parts that talk to nothing:
//
//   xcrun simctl launch <sim> com.pantessa.app -walletPreview ready -planRun ok
//   -planRun ok       every step goes through, about a second a step (the default)
//           slow      the same, about four seconds a step
//           revert    the last step is included and rejected by the network
//           lost      the wallet's answer to the last step never comes (terminal)
//           expired   the confirmation runs out after the first step (a two-step plan)
//
// The stand-in signer below is the only thing these parts ever "send" with: the signer the
// card passed is dropped. So the authenticator that asks nobody is never in front of a
// wallet that can sign. The marker lives in memory: a demo never writes the phone's hold.

enum PlanRunDemo {
    enum Script: String { case ok, slow, revert, lost, expired }

    /// The script this launch runs, or nil for the app's own parts (a real wallet client).
    static var launchScript: Script? {
        guard Features.walletStandIn != nil else { return nil }
        let name = UserDefaults.standard.string(forKey: "planRun")?.lowercased()
        return name.flatMap(Script.init(rawValue:)) ?? .ok
    }

    @MainActor
    static func parts(_ script: Script, for plan: Plan) -> PlanRunParts {
        let last = plan.steps.count - 1
        let box = Box()
        return PlanRunParts(
            signer: Signer(address: plan.wallet, lostAt: script == .lost ? last : nil),
            authenticator: Authenticator(),
            nonces: Nonces(),
            receipts: Receipts(box: box, rejectAt: script == .revert ? last : nil,
                               wait: script == .slow ? .milliseconds(3550) : .milliseconds(550)),
            hold: MemorySendHoldStore(nil),
            // The real watch: lock the simulator mid-run and the next step is not asked for.
            presence: AppPresence(),
            // Kept like a real one, under the stand-in wallet's own address, so the
            // wallet's activity has something to show. The hashes are made up.
            record: { PlanLedger.add($0) },
            uptime: { ProcessInfo.processInfo.systemUptime + (script == .expired && box.receipts > 0 ? PlanConfirmation.lifetime + 1 : 0) },
            isDemo: true)
    }

    private final class Box: @unchecked Sendable { var receipts = 0 }

    /// Applies the same floor as the real signer (a permit from the real door, for exactly
    /// this transaction, with a number), then sends nothing and makes up a hash.
    private final class Signer: WalletSigner {
        let address: String?
        private let lostAt: Int?
        private var asked = 0

        init(address: String, lostAt: Int?) {
            self.address = address
            self.lostAt = lostAt
        }

        func signMessage(_ text: String) async throws -> String { throw WalletSDKError.other("stand-in: nothing is signed") }

        func send(_ tx: EvmTx, permit: SendPermit?, nonce: Int?) async throws -> String {
            try SendFloor.check(tx, permit: permit)
            guard nonce != nil else { throw SendRefusal.noNonce }
            let mine = asked
            asked += 1
            try? await Task.sleep(for: .milliseconds(300))
            if mine == lostAt { throw URLError(.timedOut) }
            return "0x" + (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        }
    }

    /// There is no key behind the stand-in signer, so there is nothing to protect.
    private struct Authenticator: DeviceAuthenticator {
        func authenticate(reason: String) async throws { try? await Task.sleep(for: .milliseconds(500)) }
    }

    private struct Nonces: NonceSource {
        func counts(_ address: String) async throws -> NonceCounts {
            try? await Task.sleep(for: .milliseconds(150))
            return NonceCounts(mined: 7, pending: 7)
        }
    }

    private struct Receipts: ReceiptSource {
        let box: Box
        let rejectAt: Int?
        let wait: Duration

        func receipt(for hash: String, timeout: Duration) async throws -> EvmReceipt {
            try? await Task.sleep(for: wait)
            let mine = box.receipts
            box.receipts += 1
            return EvmReceipt(transactionHash: hash, succeeded: mine != rejectAt, blockNumber: 1)
        }
    }
}
#endif
