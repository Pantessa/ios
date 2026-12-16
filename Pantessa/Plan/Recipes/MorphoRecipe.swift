import Foundation

// Squad ios-plan (2026-12-15), lane lend.
// Lend on Morpho on Base and take it back, in the markets the phone pins itself
// (`MorphoPins`). The phone builds both transactions from the wish and its own pins and
// reads every 32-byte word back (`MorphoCall.read`). Nothing here takes an address, a
// market or a byte of calldata from a server.
//
//   supply(marketParams, assets, shares, onBehalf, data)       a99aad89, 10 words
//     [0-4] the market tuple   [5] assets   [6] shares = 0   [7] onBehalf = the wallet
//     [8] where `data` starts = 0x120       [9] its length = 0
//   withdraw(marketParams, assets, shares, onBehalf, receiver) 5c2bea49, 9 words
//     [0-4] the market tuple   [5] assets   [6] shares   [7] onBehalf = [8] receiver = the wallet
//     exactly one of assets and shares is zero
//
// The same layout the site's guard checks (website lib/morpho-supply.ts, `MORPHO_OP_LAYOUT`).

/// One call on the singleton, as the phone builds it and reads it.
enum MorphoCall: Equatable, Sendable {
    /// Lend exactly `assets` atoms.
    case supply(MorphoMarket, assets: Decimal)
    /// Take back exactly `assets` atoms.
    case withdraw(MorphoMarket, assets: Decimal)
    /// Take back everything `shares` are worth: the whole position, no dust left.
    case withdrawShares(MorphoMarket, shares: Decimal)

    var market: MorphoMarket {
        switch self {
        case .supply(let market, _), .withdraw(let market, _), .withdrawShares(let market, _): return market
        }
    }

    private static let zeroWord = String(repeating: "0", count: 64)
    /// Where the empty `data` of a supply starts: nine head words in.
    private static let dataOffset = 288

    /// The transaction for this call, from `wallet`, for `wallet`.
    func build(wallet: String) -> EvmTx? {
        guard let tuple = market.words, let owner = PlanABI.word(address: wallet) else { return nil }
        let data: String?
        switch self {
        case .supply(_, let assets):
            guard assets > 0, assets < PlanApprove.most else { return nil }
            data = PlanABI.calldata(MorphoPins.supplySelector, tuple + [
                PlanABI.word(uint: assets), PlanABI.word(int: 0), owner,
                PlanABI.word(int: Self.dataOffset), PlanABI.word(int: 0),
            ])
        case .withdraw(_, let assets):
            guard assets > 0, assets < PlanApprove.most else { return nil }
            data = PlanABI.calldata(MorphoPins.withdrawSelector, tuple + [PlanABI.word(uint: assets), PlanABI.word(int: 0), owner, owner])
        case .withdrawShares(_, let shares):
            guard shares > 0 else { return nil }
            data = PlanABI.calldata(MorphoPins.withdrawSelector, tuple + [PlanABI.word(int: 0), PlanABI.word(uint: shares), owner, owner])
        }
        guard let data else { return nil }
        return EvmTx(to: MorphoPins.singleton, data: data, value: "0", chainId: WalletChain.base)
    }

    /// Read a transaction as a supply or a withdraw of a pinned market, for this wallet.
    /// Every word is checked. One that is not what the phone builds: nil.
    static func read(_ tx: EvmTx, wallet: String) -> MorphoCall? {
        guard tx.chainId == WalletChain.base,
              StrictASCII.address(tx.to) == MorphoPins.singleton,
              let value = StrictASCII.value(tx.value), value.atoms == 0,
              let owner = PlanABI.word(address: wallet),
              let reader = ABIReader(tx.data), let selector = reader.selector, let args = reader.args
        else { return nil }

        let count: Int
        switch selector {
        case MorphoPins.supplySelector: count = 10
        case MorphoPins.withdrawSelector: count = 9
        default: return nil
        }
        // Exactly the words of the call and not one byte after them.
        guard args.byteCount == count * 32 else { return nil }
        var words: [String] = []
        for index in 0..<count {
            guard let word = args.word(index) else { return nil }
            words.append(word)
        }
        guard let market = MorphoPins.market(words: Array(words[0..<5])),
              words[7] == owner,
              let assets = Atoms.parse(EvmRPC.decimal(words[5])),
              let shares = Atoms.parse(EvmRPC.decimal(words[6]))
        else { return nil }

        if selector == MorphoPins.supplySelector {
            guard assets > 0, assets < PlanApprove.most, words[6] == zeroWord,
                  words[8] == PlanABI.word(int: dataOffset), words[9] == zeroWord
            else { return nil }
            return .supply(market, assets: assets)
        }
        guard words[8] == owner else { return nil }
        if words[6] == zeroWord {
            guard assets > 0, assets < PlanApprove.most else { return nil }
            return .withdraw(market, assets: assets)
        }
        guard words[5] == zeroWord, shares > 0 else { return nil }
        return .withdrawShares(market, shares: shares)
    }
}

struct MorphoRecipe: PlanRecipe {
    var offers: [PlanOffer] {
        [
            PlanOffer(verb: .supply, app: MorphoPins.app, tokens: MorphoPins.tokens),
            PlanOffer(verb: .withdraw, app: MorphoPins.app, tokens: MorphoPins.tokens),
        ]
    }

    // MARK: Facts

    /// The recipe's own facts, beside the position (`PlanFacts.positionKey`, in atoms,
    /// under the market's id and under nil for "the phone's pick"):
    /// the position in SHARES, which a withdraw of everything is built from,
    static func sharesKey(_ market: MorphoMarket) -> String {
        PlanFacts.positionKey(app: MorphoPins.app, market: market.id, token: market.token) + ":shares"
    }

    /// and what the market can pay out now, in atoms (supplied minus lent out).
    static func liquidityKey(_ market: MorphoMarket) -> String {
        PlanFacts.positionKey(app: MorphoPins.app, market: market.id, token: market.token) + ":liquidity"
    }

    func facts(for wish: PlanWish, wallet: String, chain: PlanChainReading) async throws -> PlanFacts {
        guard let wallet = StrictASCII.address(wallet) else { throw PlanRefusal.noWallet }
        let market = try Self.market(for: wish)
        async let eth = chain.ethBalance(wallet)
        async let balance = chain.balance(token: market.loanToken, owner: wallet)
        async let allowance = chain.allowance(token: market.loanToken, owner: wallet, spender: MorphoPins.singleton)
        let state = try await Self.state(of: market, wallet: wallet, chain: chain)

        var facts = PlanFacts()
        facts.eth = try await eth
        facts.balances[market.token] = try await balance
        facts.allowances[PlanFacts.allowanceKey(token: market.token, spender: MorphoPins.singleton)] = try await allowance
        guard let supplied = state.supplied.atoms, let shares = state.supplyShares.atoms, let liquidity = state.liquidity.atoms
        else { throw Self.unreadable }
        facts.positions[PlanFacts.positionKey(app: MorphoPins.app, market: nil, token: market.token)] = supplied
        facts.positions[PlanFacts.positionKey(app: MorphoPins.app, market: market.id, token: market.token)] = supplied
        facts.positions[Self.sharesKey(market)] = shares
        facts.positions[Self.liquidityKey(market)] = liquidity
        return facts
    }

    /// `position(id, wallet)` and `market(id)` on the singleton.
    static func state(of market: MorphoMarket, wallet: String, chain: PlanChainReading) async throws -> MorphoState {
        #if DEBUG
        // A stand-in wallet talks to nothing, so its position is made up here and never
        // read: nothing, or the sample of `-planPosition sample`. Only for the app's own
        // live chain: a test's fake chain is always read.
        if chain is PlanChain, Features.walletStandIn != nil {
            return MorphoDemo.state(market, argument: MorphoDemo.argument)
        }
        #endif
        guard let owner = PlanABI.word(address: wallet),
              let positionCall = PlanABI.calldata(MorphoPins.positionSelector, [market.idWord, owner]),
              let marketCall = PlanABI.calldata(MorphoPins.marketSelector, [market.idWord])
        else { throw unreadable }
        async let position = chain.call(to: MorphoPins.singleton, data: positionCall)
        async let totals = chain.call(to: MorphoPins.singleton, data: marketCall)
        let positionAnswer = try await position
        let totalsAnswer = try await totals
        // A pinned market was created long ago: one that reads as never updated is not it.
        guard let state = MorphoState(position: positionAnswer, market: totalsAnswer), !state.lastUpdate.isZero
        else { throw unreadable }
        return state
    }

    // MARK: Short of the token

    /// A lend of an exact amount that the wallet does not hold all of: the missing part.
    /// Everything else about the wish must already be right (the market, the amount), so
    /// the only thing a swap has to fix is the balance.
    func shortfall(for wish: PlanWish, facts: PlanFacts) -> PlanMoney? {
        guard wish.verb == .supply, wish.app == MorphoPins.app, wish.chainId == WalletChain.base,
              case .exact(let text) = wish.amount,
              let market = try? Self.market(for: wish), let need = try? Self.atoms(text, market),
              let balance = Self.whole(facts.balances[market.token]), need > balance, need < PlanApprove.most
        else { return nil }
        return Self.money(need - balance, market, place: nil)
    }

    // MARK: Plan

    func plan(for wish: PlanWish, wallet: String, facts: PlanFacts) throws -> Plan {
        guard let wallet = StrictASCII.address(wallet) else { throw PlanRefusal.noWallet }
        guard wish.app == MorphoPins.app, wish.chainId == WalletChain.base else { throw PlanRefusal.noRecipe }
        let market = try Self.market(for: wish)
        let token = market.token
        guard let eth = Self.whole(facts.eth) else { throw Self.unreadable }

        let call: MorphoCall
        /// What moves, in atoms, for the plan's own line.
        let moved: Decimal
        var approval: EvmTx?

        switch wish.verb {
        case .supply:
            // The allowance is only compared, never written: an unlimited one is past what
            // `Decimal` holds exactly and is still "enough".
            guard let balance = Self.whole(facts.balances[token]),
                  let allowance = facts.allowances[PlanFacts.allowanceKey(token: token, spender: MorphoPins.singleton)],
                  !allowance.isNaN, allowance >= 0
            else { throw Self.unreadable }
            switch wish.amount {
            case .exact(let text):
                moved = try Self.atoms(text, market)
                guard moved <= balance else {
                    // An empty wallet is told so plainly: "You have 0 USDC ... Lend that
                    // much or less." asked a person to lend nothing.
                    let sentence = balance > 0
                        ? "You have \(Self.show(balance, market)) \(token) in your wallet on Base. Lend that much or less."
                        : "You have no \(token) in your wallet on Base to lend."
                    throw PlanRefusal(code: "morpho-balance", sentence: sentence)
                }
            case .all:
                guard balance > 0 else {
                    throw PlanRefusal(code: "morpho-empty", sentence: "You have no \(token) in your wallet on Base to lend.")
                }
                moved = balance
            }
            guard moved < PlanApprove.most else { throw Self.unreadableAmount }
            call = .supply(market, assets: moved)
            if allowance < moved {
                guard let tx = PlanApprove.build(token: market.loanToken, spender: MorphoPins.singleton, atoms: moved) else { throw Self.readBack }
                approval = tx
            }

        case .withdraw:
            guard let supplied = Self.whole(facts.positions[PlanFacts.positionKey(app: MorphoPins.app, market: market.id, token: token)]),
                  let shares = Self.whole(facts.positions[Self.sharesKey(market)]),
                  let liquidity = Self.whole(facts.positions[Self.liquidityKey(market)])
            else { throw Self.unreadable }
            switch wish.amount {
            case .exact(let text):
                moved = try Self.atoms(text, market)
                guard supplied > 0 else { throw Self.noPosition(token) }
                guard moved <= supplied else {
                    throw PlanRefusal(code: "morpho-position", sentence: "You have \(Self.show(supplied, market)) \(token) in Morpho. Withdraw that much or less.")
                }
                call = .withdraw(market, assets: moved)
            case .all:
                guard shares > 0, supplied > 0 else { throw Self.noPosition(token) }
                moved = supplied
                call = .withdrawShares(market, shares: shares)
            }
            guard moved <= liquidity else {
                throw PlanRefusal(code: "morpho-liquidity", sentence: "This Morpho market can pay out \(Self.show(liquidity, market)) \(token) right now. The rest is lent out. Withdraw that much or less, or try again later.")
            }

        case .wrap, .unwrap, .register:
            throw PlanRefusal.noRecipe
        }

        guard eth > 0 else {
            throw PlanRefusal(code: "morpho-no-eth", sentence: "You need a little ETH on Base to pay the network fee. Add some, then try again.")
        }

        // Build, then read back: a step is kept only when the phone's own reader says it
        // is exactly the call that was meant.
        guard let tx = call.build(wallet: wallet), MorphoCall.read(tx, wallet: wallet) == call,
              let reading = reading(of: tx, wallet: wallet)
        else { throw Self.readBack }

        var steps: [PlanStep] = []
        let amount = MorphoPins.human(moved, decimals: market.decimals)
        if let approval {
            guard let read = PlanApprove.read(approval), read.token == market.loanToken, read.spender == MorphoPins.singleton,
                  read.atoms == moved, let approvalReading = self.reading(of: approval, wallet: wallet), approvalReading.kind == .approve
            else { throw Self.readBack }
            steps.append(PlanStep(id: 0, app: MorphoPins.app, title: "Let Morpho take \(amount) \(token)", tx: approval, reading: approvalReading))
        }
        let title: String
        switch call {
        case .supply: title = "Lend \(amount) \(token)"
        case .withdraw: title = "Withdraw \(amount) \(token)"
        case .withdrawShares: title = "Withdraw all your \(token)"
        }
        steps.append(PlanStep(id: steps.count, app: MorphoPins.app, title: title, tx: tx, reading: reading))

        let inWallet = Self.money(moved, market, place: nil)
        let inMorpho = Self.money(moved, market, place: MorphoPins.place)
        let lending = wish.verb == .supply
        return Plan(
            wish: wish,
            wallet: wallet,
            steps: steps,
            line: PlanWords.sentence(wish.verb, app: MorphoPins.app, token: token, amount: .exact(amount)),
            leaves: lending ? inWallet : inMorpho,
            arrives: lending ? inMorpho : inWallet
        )
    }

    // MARK: Reading

    func reading(of tx: EvmTx, wallet: String) -> PlanReading? {
        guard let wallet = StrictASCII.address(wallet) else { return nil }
        if let call = MorphoCall.read(tx, wallet: wallet) { return Self.reading(of: call) }
        return Self.approvalReading(of: tx)
    }

    /// An approval the recipe builds: a pinned market's loan token, to the singleton, for
    /// an exact amount, on Base. `PlanApprove.read` refuses an unlimited one.
    private static func approvalReading(of tx: EvmTx) -> PlanReading? {
        guard tx.chainId == WalletChain.base, let approval = PlanApprove.read(tx),
              approval.spender == MorphoPins.singleton,
              let market = MorphoPins.markets.first(where: { $0.loanToken == approval.token })
        else { return nil }
        return PlanReading(
            kind: .approve,
            leaves: nil,
            arrives: nil,
            contract: market.loanToken,
            contractName: "\(market.token) on Base",
            checks: [
                "Only Morpho on Base may take it",
                "The approval is for exactly \(MorphoPins.human(approval.atoms, decimals: market.decimals)) \(market.token)",
                "Nothing leaves your wallet in this step",
            ]
        )
    }

    private static func reading(of call: MorphoCall) -> PlanReading {
        let market = call.market
        let into = "the \(market.token) market backed by \(market.collateral)"
        switch call {
        case .supply(_, let assets):
            return PlanReading(
                kind: .supply,
                leaves: money(assets, market, place: nil),
                arrives: money(assets, market, place: MorphoPins.place),
                contract: MorphoPins.singleton,
                contractName: MorphoPins.name,
                checks: [
                    "Goes to Morpho on Base",
                    "Into \(into)",
                    "Lends exactly \(MorphoPins.human(assets, decimals: market.decimals)) \(market.token)",
                    "Only your wallet can take it back",
                ]
            )
        case .withdraw(_, let assets):
            return PlanReading(
                kind: .withdraw,
                leaves: money(assets, market, place: MorphoPins.place),
                arrives: money(assets, market, place: nil),
                contract: MorphoPins.singleton,
                contractName: MorphoPins.name,
                checks: [
                    "Comes from Morpho on Base",
                    "Out of \(into)",
                    "Takes back exactly \(MorphoPins.human(assets, decimals: market.decimals)) \(market.token)",
                    "Paid to your wallet and no one else",
                ]
            )
        case .withdrawShares:
            // The bytes carry shares, not an amount: the step says "all your", and the
            // plan's own `leaves` and `arrives` carry the amount read from the chain.
            return PlanReading(
                kind: .withdraw,
                leaves: PlanMoney(symbol: market.token, human: "all your", atoms: "", place: MorphoPins.place),
                arrives: PlanMoney(symbol: market.token, human: "all your", atoms: ""),
                contract: MorphoPins.singleton,
                contractName: MorphoPins.name,
                checks: [
                    "Comes from Morpho on Base",
                    "Out of \(into)",
                    "Takes back everything you have there, with what it earned",
                    "Paid to your wallet and no one else",
                ]
            )
        }
    }

    // MARK: Wish

    func wish(in tx: EvmTx, wallet: String) -> PlanWish? {
        guard let wallet = StrictASCII.address(wallet), let call = MorphoCall.read(tx, wallet: wallet) else { return nil }
        let market = call.market
        switch call {
        case .supply(_, let assets):
            return PlanWords.wish(.supply, app: MorphoPins.app, token: market.token, amount: .exact(MorphoPins.human(assets, decimals: market.decimals)))
        case .withdraw(_, let assets):
            return PlanWords.wish(.withdraw, app: MorphoPins.app, token: market.token, amount: .exact(MorphoPins.human(assets, decimals: market.decimals)))
        case .withdrawShares:
            return PlanWords.wish(.withdraw, app: MorphoPins.app, token: market.token, amount: .all)
        }
    }

    // MARK: Rate

    /// What lending in the market earns a year now, read from the chain: the rate model's
    /// borrow rate, times how much of the market is lent out, less Morpho's fee.
    func rate(for wish: PlanWish, chain: PlanChainReading) async -> Double? {
        #if DEBUG
        // A stand-in reads nothing: its rate is the sample's, like its balances.
        if chain is PlanChain, Features.walletStandIn != nil {
            return (try? Self.market(for: wish)).flatMap { MorphoDemo.rate($0) }
        }
        #endif
        guard let market = try? Self.market(for: wish), let tuple = market.words,
              let marketCall = PlanABI.calldata(MorphoPins.marketSelector, [market.idWord]),
              let totals = try? await chain.call(to: MorphoPins.singleton, data: marketCall),
              let state = MorphoState(position: "0x" + String(repeating: "0", count: 192), market: totals),
              !state.lastUpdate.isZero,
              let supplied = state.totalSupplyAssets.atoms, supplied > 0,
              let borrowed = state.totalBorrowAssets.atoms, let fee = state.fee.atoms,
              let rateCall = PlanABI.calldata(MorphoPins.borrowRateViewSelector, tuple + state.marketWords),
              let answer = try? await chain.call(to: market.irm, data: rateCall),
              let reader = ABIReader(answer), reader.byteCount == 32,
              let perSecond = Atoms.parse(reader.uint(0))
        else { return nil }
        let wad = 1e18
        let borrowRate = NSDecimalNumber(decimal: perSecond).doubleValue / wad
        let lentOut = NSDecimalNumber(decimal: borrowed).doubleValue / NSDecimalNumber(decimal: supplied).doubleValue
        let kept = 1 - NSDecimalNumber(decimal: fee).doubleValue / wad
        let secondsInAYear = 31_536_000.0
        let rate = (exp(borrowRate * secondsInAYear) - 1) * lentOut * kept
        return rate.isFinite && rate >= 0 && rate < 5 ? rate : nil
    }

    // MARK: Pieces

    /// The pinned market of a wish: the phone's pick for the token, and the one the wish
    /// names when it names one.
    static func market(for wish: PlanWish) throws -> MorphoMarket {
        guard let market = MorphoPins.market(token: wish.token), wish.market == nil || wish.market?.lowercased() == market.id else {
            throw PlanRefusal(code: "morpho-no-market", sentence: "This version of the app has no Morpho market for that. It lends \(MorphoPins.tokens.joined(separator: " and ")) on Base.")
        }
        return market
    }

    /// A typed amount in atoms, or the refusal that says what is wrong with it.
    private static func atoms(_ text: String, _ market: MorphoMarket) throws -> Decimal {
        let scalars = Array(text.unicodeScalars)
        let dots = scalars.filter { $0 == "." }.count
        guard !scalars.isEmpty, dots <= 1, scalars.contains(where: StrictASCII.isDigit),
              scalars.allSatisfy({ StrictASCII.isDigit($0) || $0 == "." })
        else { throw unreadableAmount }
        if let dot = scalars.firstIndex(of: "."), scalars.count - dot - 1 > market.decimals {
            throw PlanRefusal(code: "morpho-precise", sentence: "\(market.token) has \(market.decimals) decimal places. Write the amount with \(market.decimals) or fewer.")
        }
        guard let atoms = Atoms.fromHuman(text, decimals: market.decimals), atoms < PlanApprove.most
        else { throw unreadableAmount }
        guard atoms > 0 else { throw PlanRefusal(code: "morpho-zero", sentence: "Enter an amount above zero.") }
        return atoms
    }

    /// A fact that is a whole, non-negative number of atoms. Nil: missing or not one.
    private static func whole(_ value: Decimal?) -> Decimal? {
        guard let value, PlanABI.digits(value) != nil else { return nil }
        return value
    }

    /// What a wallet HAS, for a refusal's sentence: at most six places, rounded down (every
    /// place when six would read as nothing). Never used for what moves.
    private static func show(_ atoms: Decimal, _ market: MorphoMarket) -> String {
        let short = MorphoPins.human(atoms, decimals: market.decimals, places: 6)
        return short == "0" ? MorphoPins.human(atoms, decimals: market.decimals) : short
    }

    /// What moves, with every place: the card never says less than what leaves.
    private static func money(_ atoms: Decimal, _ market: MorphoMarket, place: String?) -> PlanMoney {
        PlanMoney(symbol: market.token, human: MorphoPins.human(atoms, decimals: market.decimals), atoms: PlanABI.digits(atoms) ?? "0", place: place)
    }

    private static func noPosition(_ token: String) -> PlanRefusal {
        PlanRefusal(code: "morpho-no-position", sentence: "You have no \(token) in Morpho to withdraw.")
    }

    static let unreadable = PlanRefusal(code: "morpho-unreadable", sentence: "The app could not read Morpho on Base just now. Try again in a moment.")
    static let unreadableAmount = PlanRefusal(code: "morpho-amount", sentence: "The app could not read that amount. Write it in plain digits, like 50 or 0.5.")
    static let readBack = PlanRefusal(code: "read-back", sentence: "The app built a step that did not read back as what you asked, so it will not sign it.")
}
