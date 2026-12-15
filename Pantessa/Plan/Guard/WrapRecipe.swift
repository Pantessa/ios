import Foundation

// Squad ios-plan (2026-12-15), lane guard.
//
// Wrap ETH to WETH and unwrap it, on the WETH contract on Base (`PinnedBase.weth`,
// compiled in). One transaction, no approval, no fee taken, nothing that changes with time.
//
//   wrap    `deposit()`          selector d0e30db0, no arguments, carrying exactly the ETH
//   unwrap  `withdraw(uint256)`  selector 2e1a7d4d, one word, carrying no ETH
//
// Both selectors are checked against `Keccak256` in `PlanWrapTests`. The site builds the
// same two calls (`lib/weth-wrap.ts`: `buildWethWrapTx`, `buildWethUnwrapTx`) and its
// guard checks the same things: the chain's WETH and nothing else, calldata that is
// exactly the selector (wrap) or the selector and one word (unwrap), the value exactly
// the amount (wrap) or exactly zero (unwrap).
//
// The WETH contract credits and pays `msg.sender`: there is no recipient to get wrong.

struct WrapRecipe: PlanRecipe {
    static let contract = PinnedBase.weth
    static let contractName = "the WETH contract on Base"
    /// `deposit()`
    static let depositSelector = "d0e30db0"
    /// `withdraw(uint256)`
    static let withdrawSelector = "2e1a7d4d"
    static let decimals = 18

    /// ETH a wrap leaves in the wallet for network fees: 0.0002 ETH. The site keeps the
    /// same back on Base (`lib/weth-wrap.ts`, `WRAP_GAS_RESERVE_ETH[8453]`). It is twenty
    /// times the floor a plain send keeps (`TransferGuard.feeReserveWei`), because ETH that
    /// was wrapped cannot pay a fee: it has to pay for this wrap and still leave enough to
    /// unwrap, send or swap afterwards. A floor, not an estimate.
    static let feeReserveWei: Decimal = 200_000_000_000_000
    /// ETH an unwrap needs in the wallet to pay its own fee: the floor a send keeps.
    static let unwrapFeeWei: Decimal = TransferGuard.feeReserveWei

    var offers: [PlanOffer] {
        [
            PlanOffer(verb: .wrap, app: PlanWish.wrapped, tokens: ["ETH"]),
            PlanOffer(verb: .unwrap, app: PlanWish.wrapped, tokens: ["WETH"]),
        ]
    }

    // MARK: What the chain says

    func facts(for wish: PlanWish, wallet: String, chain: PlanChainReading) async throws -> PlanFacts {
        guard takes(wish) else { throw PlanRefusal.noRecipe }
        guard let wallet = StrictASCII.address(wallet) else { throw PlanRefusal.noWallet }
        async let eth = chain.ethBalance(wallet)
        async let weth = chain.balance(token: Self.contract, owner: wallet)
        let (wei, wrapped) = try await (eth, weth)
        return PlanFacts(eth: wei, balances: ["ETH": wei, "WETH": wrapped])
    }

    // MARK: Build, then read back

    func plan(for wish: PlanWish, wallet: String, facts: PlanFacts) throws -> Plan {
        guard takes(wish), wish.market == nil else { throw PlanRefusal.noRecipe }
        guard let wallet = StrictASCII.address(wallet) else { throw PlanRefusal.noWallet }
        let wrapping = wish.verb == .wrap
        let atoms = try wrapping
            ? Self.wrapAtoms(wish.amount, eth: facts.eth)
            : Self.unwrapAtoms(wish.amount, weth: facts.balances["WETH"] ?? 0, eth: facts.eth)

        guard let tx = wrapping ? Self.wrapTx(atoms: atoms) : Self.unwrapTx(atoms: atoms),
              let reading = self.reading(of: tx, wallet: wallet),
              reading.kind == (wrapping ? .wrap : .unwrap),
              let leaves = reading.leaves, let arrives = reading.arrives,
              leaves.atoms == PlanABI.digits(atoms), arrives.atoms == leaves.atoms
        else { throw Self.readBack }

        let line = PlanWords.sentence(wish.verb, app: PlanWish.wrapped, token: leaves.symbol, amount: .exact(leaves.human))
        let step = PlanStep(id: 0, app: PlanWish.wrapped, title: line, tx: tx, reading: reading)
        return Plan(wish: wish, wallet: wallet, steps: [step], line: line, leaves: leaves, arrives: arrives)
    }

    /// How much ETH a wrap moves, or why not.
    static func wrapAtoms(_ amount: PlanWish.Amount, eth: Decimal) throws -> Decimal {
        switch amount {
        case .all:
            guard eth > feeReserveWei else { throw nothingToWrap(eth: eth) }
            return eth - feeReserveWei
        case .exact(let typed):
            let atoms = try self.atoms(typed, verb: .wrap)
            guard atoms <= eth else { throw moreThanBalance(asked: atoms, held: eth, symbol: "ETH") }
            guard atoms + feeReserveWei <= eth else { throw keepTheFee(eth: eth) }
            return atoms
        }
    }

    /// How much WETH an unwrap moves, or why not.
    static func unwrapAtoms(_ amount: PlanWish.Amount, weth: Decimal, eth: Decimal) throws -> Decimal {
        let atoms: Decimal
        switch amount {
        case .all:
            guard weth > 0 else { throw nothingToUnwrap }
            atoms = weth
        case .exact(let typed):
            atoms = try self.atoms(typed, verb: .unwrap)
            guard atoms <= weth else { throw moreThanBalance(asked: atoms, held: weth, symbol: "WETH") }
        }
        guard eth >= unwrapFeeWei else { throw noFee }
        return atoms
    }

    /// Typed digits into wei. Plain ASCII digits with at most one dot, at most 18 places,
    /// above zero. Nothing is rounded: an amount that is not exact in wei is refused.
    static func atoms(_ typed: String, verb: PlanWish.Verb) throws -> Decimal {
        let scalars = typed.unicodeScalars
        guard !typed.isEmpty, scalars.allSatisfy({ StrictASCII.isDigit($0) || $0 == "." }),
              scalars.contains(where: StrictASCII.isDigit), scalars.filter({ $0 == "." }).count <= 1
        else { throw unreadable }
        if let dot = typed.firstIndex(of: "."), typed[typed.index(after: dot)...].count > decimals { throw tooPrecise }
        guard let atoms = Atoms.fromHuman(typed, decimals: decimals) else { throw unreadable }
        guard atoms > 0 else { throw zero(verb) }
        return atoms
    }

    /// `deposit()` on the WETH contract, carrying exactly `atoms` wei.
    static func wrapTx(atoms: Decimal) -> EvmTx? {
        guard atoms > 0, let value = PlanABI.digits(atoms) else { return nil }
        return EvmTx(to: contract, data: "0x" + depositSelector, value: value, chainId: WalletChain.base)
    }

    /// `withdraw(atoms)` on the WETH contract, carrying no ETH.
    static func unwrapTx(atoms: Decimal) -> EvmTx? {
        guard atoms > 0, let data = PlanABI.calldata(withdrawSelector, [PlanABI.word(uint: atoms)]) else { return nil }
        return EvmTx(to: contract, data: data, value: "0", chainId: WalletChain.base)
    }

    // MARK: The reading the door runs before every send

    /// Strict: the transaction is read, built again from what was read, and must be
    /// byte for byte the one that was handed in. So it is on Base, to exactly the pinned
    /// contract in lowercase, with exactly the selector (wrap) or the selector and one
    /// word (unwrap), and its value is written the one canonical way: the amount in plain
    /// digits for a wrap, "0" for an unwrap. A missing value, "0x0", a leading zero, a
    /// capital letter, one byte more: nil.
    func reading(of tx: EvmTx, wallet: String) -> PlanReading? {
        guard StrictASCII.address(wallet) != nil, tx.chainId == WalletChain.base, tx.to == Self.contract,
              let reader = ABIReader(tx.data), let selector = reader.selector
        else { return nil }
        switch selector {
        case Self.depositSelector:
            guard reader.byteCount == 4, let value = StrictASCII.value(tx.value), value.atoms > 0,
                  Self.wrapTx(atoms: value.atoms) == tx
            else { return nil }
            return Self.reading(.wrap, atoms: value.atoms)
        case Self.withdrawSelector:
            guard let args = reader.args, args.byteCount == 32, let atoms = Atoms.parse(args.uint(0)), atoms > 0,
                  Self.unwrapTx(atoms: atoms) == tx
            else { return nil }
            return Self.reading(.unwrap, atoms: atoms)
        default:
            return nil
        }
    }

    private static func reading(_ kind: PlanReading.Kind, atoms: Decimal) -> PlanReading? {
        guard let digits = PlanABI.digits(atoms), let human = human(atoms) else { return nil }
        let eth = PlanMoney(symbol: "ETH", human: human, atoms: digits)
        let weth = PlanMoney(symbol: "WETH", human: human, atoms: digits)
        let wrapping = kind == .wrap
        return PlanReading(
            kind: kind,
            leaves: wrapping ? eth : weth,
            arrives: wrapping ? weth : eth,
            contract: contract,
            contractName: contractName,
            checks: wrapping
                ? ["Goes to the WETH contract on Base", "1 WETH for 1 ETH, no fee taken", "The WETH arrives in this wallet", "Nothing else is called"]
                : ["Goes to the WETH contract on Base", "1 ETH for 1 WETH, no fee taken", "The ETH arrives in this wallet", "Nothing else is called"]
        )
    }

    // MARK: The site's transaction, as a wish

    /// The site's wrap or unwrap `txRequest`, read as what it asks for. The transaction is
    /// never signed: the phone builds its own from the wish. Looser than `reading` only
    /// where it cannot matter (letter case, a value of zero left out or written as hex),
    /// and as strict about the rest: Base, the pinned contract, exactly the selector or
    /// the selector and one word, ETH only on a wrap.
    func wish(in tx: EvmTx, wallet: String) -> PlanWish? {
        guard StrictASCII.address(wallet) != nil, tx.chainId == WalletChain.base,
              StrictASCII.address(tx.to) == Self.contract, let value = StrictASCII.value(tx.value),
              let reader = ABIReader(tx.data), let selector = reader.selector
        else { return nil }
        switch selector {
        case Self.depositSelector:
            guard reader.byteCount == 4, value.atoms > 0, let human = Self.human(value.atoms) else { return nil }
            return PlanWords.wish(.wrap, app: PlanWish.wrapped, token: "ETH", amount: .exact(human))
        case Self.withdrawSelector:
            guard value.atoms == 0, let args = reader.args, args.byteCount == 32,
                  let atoms = Atoms.parse(args.uint(0)), atoms > 0, let human = Self.human(atoms)
            else { return nil }
            return PlanWords.wish(.unwrap, app: PlanWish.wrapped, token: "WETH", amount: .exact(human))
        default:
            return nil
        }
    }

    // MARK: Amounts as words

    /// Wei as ETH, EXACT: every place that is not zero is written, nothing is rounded.
    /// "10000000000000000" is "0.01". The card's line and Face ID say this number, so it
    /// is never less than what moves. `Atoms.fromHuman` reads it back to the same wei.
    static func human(_ atoms: Decimal) -> String? {
        guard let digits = PlanABI.digits(atoms) else { return nil }
        let padded = String(repeating: "0", count: max(0, decimals + 1 - digits.utf8.count)) + digits
        let whole = padded.dropLast(decimals)
        var fraction = Substring(padded.suffix(decimals))
        while fraction.last == "0" { fraction.removeLast() }
        return fraction.isEmpty ? String(whole) : "\(whole).\(fraction)"
    }

    private static func words(_ atoms: Decimal) -> String { human(atoms) ?? "0" }

    // MARK: Refusals (a code for the tests, a sentence for a person)

    static let unreadable = PlanRefusal(code: "amount-unreadable", sentence: "The app could not read that amount. Write it as a plain number, like 0.01.")
    static let tooPrecise = PlanRefusal(code: "amount-too-precise", sentence: "That amount has more decimal places than ETH has (18). Write a shorter one.")
    static func zero(_ verb: PlanWish.Verb) -> PlanRefusal {
        PlanRefusal(code: "amount-zero", sentence: "The amount is zero. Say how much to \(verb == .wrap ? "wrap" : "unwrap").")
    }
    static func moreThanBalance(asked: Decimal, held: Decimal, symbol: String) -> PlanRefusal {
        PlanRefusal(code: "more-than-balance", sentence: "This wallet has \(words(held)) \(symbol) on Base. That is less than \(words(asked)) \(symbol).")
    }
    static func keepTheFee(eth: Decimal) -> PlanRefusal {
        let most = eth - feeReserveWei
        let advice = most > 0 ? "You can wrap up to \(words(most)) ETH." : "Add ETH to this wallet first."
        return PlanRefusal(code: "keep-the-fee", sentence: "A wrap leaves \(words(feeReserveWei)) ETH in the wallet to pay network fees. \(advice)")
    }
    static func nothingToWrap(eth: Decimal) -> PlanRefusal {
        PlanRefusal(code: "nothing-to-wrap", sentence: "This wallet has \(words(eth)) ETH on Base. A wrap leaves \(words(feeReserveWei)) ETH to pay network fees, so there is nothing to wrap.")
    }
    static let nothingToUnwrap = PlanRefusal(code: "nothing-to-unwrap", sentence: "This wallet has no WETH on Base to unwrap.")
    static let noFee = PlanRefusal(code: "no-fee", sentence: "Unwrapping needs a little ETH on Base to pay the network fee. Add ETH to this wallet, then try again.")
    static let readBack = PlanRefusal(code: "read-back", sentence: "The app built a step that did not read back as what you asked, so it will not sign it.")
}
