import Foundation

// Lane wallet-core (2026-11-30): a tiny JSON-RPC reader for Base. Reads only:
// the pending nonce before a send (CDP's own nonce was found stale on the website,
// see `components/SendTxButton.tsx`), receipts, ETH and ERC-20 balances.

enum EvmRPCError: Error, Equatable {
    case offline
    case http(Int)
    case rpc(code: Int, message: String)
    case badResponse
    case timedOut
}

struct EvmReceipt: Equatable, Sendable {
    let transactionHash: String
    /// true when `status` is 0x1.
    let succeeded: Bool
    let blockNumber: Int
}

struct EvmRPC: Sendable {
    /// Base's public endpoint. No key, no account.
    static let baseMainnet = URL(string: "https://mainnet.base.org")!

    private let endpoint: URL
    private let session: URLSession

    init(endpoint: URL = EvmRPC.baseMainnet, session: URLSession? = nil) {
        self.endpoint = endpoint
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.httpCookieStorage = nil
            config.httpShouldSetCookies = false
            config.timeoutIntervalForRequest = 15
            self.session = URLSession(configuration: config)
        }
    }

    // MARK: Reads

    /// `eth_getTransactionCount(address, "pending")`.
    func pendingNonce(_ address: String) async throws -> Int {
        let hex: String = try await call("eth_getTransactionCount", [address, "pending"])
        guard let n = Self.int(hex) else { throw EvmRPCError.badResponse }
        return n
    }

    /// `eth_getTransactionCount(address, "latest")`: how many of this address's
    /// transactions are mined. The next one to be mined has this number.
    func minedNonce(_ address: String) async throws -> Int {
        let hex: String = try await call("eth_getTransactionCount", [address, "latest"])
        guard let n = Self.int(hex) else { throw EvmRPCError.badResponse }
        return n
    }

    /// Wei, as the node's hex quantity (`0x…`). `EvmRPC.decimal(_:)` turns it into digits.
    func ethBalance(_ address: String) async throws -> String {
        try await call("eth_getBalance", [address, "latest"])
    }

    /// ERC-20 `balanceOf(owner)` in the token's smallest unit, as a hex quantity.
    func erc20Balance(token: String, owner: String) async throws -> String {
        let data = try Self.balanceOfCalldata(owner: owner)
        return try await call("eth_call", [["to": token, "data": data], "latest"] as [Any])
    }

    /// Polls until the transaction is mined or `timeout` passes.
    func waitForReceipt(_ hash: String, timeout: Duration = .seconds(90), every interval: Duration = .seconds(2)) async throws -> EvmReceipt {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while true {
            if let receipt = try await receipt(hash) { return receipt }
            if clock.now >= deadline { throw EvmRPCError.timedOut }
            try await Task.sleep(for: interval)
        }
    }

    /// nil while the transaction is not mined.
    func receipt(_ hash: String) async throws -> EvmReceipt? {
        let raw: ReceiptBody? = try await callAllowingNull("eth_getTransactionReceipt", [hash])
        guard let raw else { return nil }
        guard let block = Self.int(raw.blockNumber) else { throw EvmRPCError.badResponse }
        return EvmReceipt(transactionHash: raw.transactionHash, succeeded: raw.status == "0x1", blockNumber: block)
    }

    // MARK: Pure helpers (tested)

    /// `0x70a08231` + the owner left-padded to 32 bytes.
    static func balanceOfCalldata(owner: String) throws -> String {
        let bare = owner.lowercased().hasPrefix("0x") ? String(owner.dropFirst(2)) : owner
        guard bare.count == 40, bare.allSatisfy(\.isHexDigit) else { throw EvmRPCError.badResponse }
        return "0x70a08231" + String(repeating: "0", count: 24) + bare.lowercased()
    }

    /// A transaction hash: `0x` and exactly 64 ASCII hex digits (security.md L11). Checked
    /// before a hash the wallet handed back is linked or asked about.
    static func isHash(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        guard bytes.count == 66, bytes[0] == 48, bytes[1] == 120 else { return false }
        return bytes.dropFirst(2).allSatisfy { (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }
    }

    /// The basescan page of a transaction, or nil when `hash` is not a hash.
    static func basescan(tx hash: String) -> URL? {
        isHash(hash) ? URL(string: "https://basescan.org/tx/\(hash)") : nil
    }

    /// A hex quantity from a node. Plain ASCII hex digits only (security.md L11):
    /// `Int("-1", radix: 16)` is -1, and a negative count would read as "did go out".
    static func int(_ hex: String) -> Int? {
        let bare = hex.hasPrefix("0x") ? String(hex.dropFirst(2)) : hex
        if bare.isEmpty { return 0 }
        guard bare.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }) else { return nil }
        return Int(bare, radix: 16)
    }

    /// A hex quantity of any size as base-10 digits ("0x0de0b6b3a7640000" → "1000000000000000000").
    static func decimal(_ hex: String) -> String? {
        let bare = hex.hasPrefix("0x") ? String(hex.dropFirst(2)) : hex
        var digits: [UInt8] = [0] // little-endian base 10
        for ch in bare {
            guard let v = ch.hexDigitValue else { return nil }
            var carry = v
            for i in digits.indices {
                let x = Int(digits[i]) * 16 + carry
                digits[i] = UInt8(x % 10)
                carry = x / 10
            }
            while carry > 0 { digits.append(UInt8(carry % 10)); carry /= 10 }
        }
        while digits.count > 1, digits.last == 0 { digits.removeLast() }
        return String(digits.reversed().map { Character(String($0)) })
    }

    // MARK: Transport

    private struct ReceiptBody: Decodable {
        let transactionHash: String
        let status: String?
        let blockNumber: String
    }

    private struct Envelope<T: Decodable>: Decodable {
        struct Failure: Decodable { let code: Int; let message: String }
        let result: T?
        let error: Failure?
    }

    private func call<T: Decodable>(_ method: String, _ params: [Any]) async throws -> T {
        guard let result: T = try await callAllowingNull(method, params) else { throw EvmRPCError.badResponse }
        return result
    }

    /// A JSON null `result` is a real answer for some methods (an unmined receipt).
    private func callAllowingNull<T: Decodable>(_ method: String, _ params: [Any]) async throws -> T? {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let body: [String: Any] = ["jsonrpc": "2.0", "id": 1, "method": method, "params": params]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw EvmRPCError.offline
        }
        guard let http = response as? HTTPURLResponse else { throw EvmRPCError.badResponse }
        guard (200..<300).contains(http.statusCode) else { throw EvmRPCError.http(http.statusCode) }
        let envelope: Envelope<T>
        do { envelope = try JSONDecoder().decode(Envelope<T>.self, from: data) } catch { throw EvmRPCError.badResponse }
        if let failure = envelope.error { throw EvmRPCError.rpc(code: failure.code, message: failure.message) }
        return envelope.result
    }
}
