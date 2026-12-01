#if DEBUG
import Foundation

// Wallet tab (2026-12-01), DEBUG ONLY, compiled out of Release: the send sheet in each
// state with `MockSigner`, made-up balances and a demo authenticator. A "Demo, nothing
// is sent" band sits on top of every state. No key, no network, nothing sent.
//
//   xcrun simctl launch booted com.pantessa.app -wallet YES -walletPreview ready \
//     -walletBalances sample -tab wallet -sendDemo review
//   states: entry | review | done | checksum | nogas | toomuch | unconfirmed | unknown | rejected

enum SendDemo {
    static let wallet = "0x7eCA937acC3E65a7f12bF50dBA2015E551Ab261c"
    /// EIP-55's own first test address.
    static let recipient = "0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed"

    /// 12.50 USDC and 0.004213 ETH, as the wallet tab's sample shows.
    static let usdc = TransferBalances(token: 12_500_000, eth: 4_213_000_000_000_000)
    static let eth = TransferBalances(token: 4_213_000_000_000_000, eth: 4_213_000_000_000_000)

    struct Balances: TransferBalanceSource {
        var noGas = false
        func balances(of address: String, token: PinnedBase.Token) async throws -> TransferBalances {
            if token.isNative { return SendDemo.eth }
            return noGas ? TransferBalances(token: SendDemo.usdc.token, eth: 0) : SendDemo.usdc
        }
    }

    struct Receipts: ReceiptSource {
        var unconfirmed = false
        var rejected = false
        func receipt(for hash: String, timeout: Duration) async throws -> EvmReceipt {
            if unconfirmed { throw TwoSourceReceipts.Check.unconfirmed }
            return EvmReceipt(transactionHash: hash, succeeded: !rejected, blockNumber: 1)
        }
    }

    /// Demo only (`unknown`): a send that throws after the signer was called.
    private final class LostAnswerSigner: WalletSigner {
        let address: String? = SendDemo.wallet
        func signMessage(_ text: String) async throws -> String { throw URLError(.timedOut) }
        func send(_ tx: EvmTx, permit: SendPermit?, nonce: Int?) async throws -> String { throw URLError(.timedOut) }
    }

    struct Nonces: NonceSource {
        func counts(_ address: String) async throws -> NonceCounts { NonceCounts(mined: 7, pending: 7) }
    }

    /// Demo only: there is no real key behind `MockSigner`, so there is nothing to protect.
    /// Private (security.md L7): nothing outside this file can pair it with a real signer.
    private struct DemoAuthenticator: DeviceAuthenticator {
        func authenticate(reason: String) async throws {}
    }

    @MainActor
    static func model(_ state: String) async -> SendModel {
        let signer: WalletSigner = state == "unknown" ? LostAnswerSigner() : MockSigner(address: wallet)
        let model = SendModel(usd: ["ETH": 1709.9, "USDC": 1], isDemo: true, signer: { signer },
                              balances: Balances(noGas: state == "nogas"),
                              receipts: Receipts(unconfirmed: state == "unconfirmed", rejected: state == "rejected"),
                              authenticator: DemoAuthenticator(), nonces: Nonces(), hold: MemorySendHoldStore(),
                              decimalMark: ".")
        model.accountAddress = { nil }
        model.demoSet(held: ["USDC": state == "nogas" ? TransferBalances(token: usdc.token, eth: 0) : usdc, "ETH": eth])
        model.amountText = state == "toomuch" ? "50" : "5"
        // One capital changed: the checksum no longer matches.
        model.recipientText = state == "checksum" ? recipient.replacingOccurrences(of: "5aAeb", with: "5aaeb") : recipient
        if state == "entry" { return model }
        await model.review()
        if ["review", "checksum", "nogas", "toomuch"].contains(state) { return model }
        await model.executor?.confirm()
        return model
    }
}
#endif
