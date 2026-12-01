import Foundation
import Observation
import Security
import UIKit

/// Where the one secret lives. The app uses the Keychain; tests use memory.
protocol CredentialVault {
    func read() -> String?
    /// fix2 (verify N1): "no item" told apart from "could not read" (a locked phone).
    func readResult() -> VaultRead
    @discardableResult func save(_ secret: String) -> Bool
    func delete()
}

enum VaultRead: Equatable {
    case found(String)
    /// The Keychain says the item does not exist (`errSecItemNotFound`).
    case notFound
    /// The read failed for another reason (`errSecInteractionNotAllowed` before first
    /// unlock, or any other status). Nothing about the saved identity may be cleared.
    case unavailable(OSStatus)
}

extension CredentialVault {
    /// Today's behaviour for vaults that cannot fail: nil is "no item".
    func readResult() -> VaultRead { read().map(VaultRead.found) ?? .notFound }
}

/// The Keychain, on this device only: not in backups, not synced to iCloud.
/// The item is the same one version 1.0 saved an access key in, so a key saved
/// before the update is still read after it.
struct KeychainVault: CredentialVault {
    private static let service = "com.pantessa.app.access-key"
    private static let account = "default"

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: Self.account,
        ]
    }

    func read() -> String? {
        if case .found(let secret) = readResult() { return secret }
        return nil
    }

    func readResult() -> VaultRead {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return .notFound }
        guard status == errSecSuccess, let data = item as? Data,
              let secret = String(data: data, encoding: .utf8) else { return .unavailable(status) }
        return .found(secret)
    }

    @discardableResult
    func save(_ secret: String) -> Bool {
        SecItemDelete(baseQuery as CFDictionary)
        var query = baseQuery
        query[kSecValueData as String] = Data(secret.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    func delete() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}

final class MemoryVault: CredentialVault {
    private var secret: String?

    init(_ secret: String? = nil) { self.secret = secret }

    func read() -> String? { secret }

    @discardableResult
    func save(_ secret: String) -> Bool {
        self.secret = secret
        return true
    }

    func delete() { secret = nil }
}

/// Whether this iPhone is connected to a Pantessa account, how, and the steps
/// of getting connected. The only place that knows what the credential is.
@MainActor
@Observable
final class Account {
    /// What the app is doing about connecting right now.
    enum Activity: Equatable {
        case idle
        /// The sign-in sheet is open and the person is in it.
        case waitingForSignIn
        /// Swapping the sign-in code for a token.
        case finishingSignIn
        /// Swapping a pair code for a token.
        case pairing
        /// Checking a pasted access key.
        case checkingKey
        /// Telling the site to forget this iPhone.
        case signingOut
    }

    /// What can be tried again after a problem.
    enum Retry: Equatable {
        case signIn
        case finishSignIn(code: String, verifier: String)
        case pair(code: String)
    }

    /// Something went wrong while connecting. Always a sentence, and a way on.
    struct Problem: Equatable {
        enum Kind: Equatable {
            case pairCode, signInCode, rateLimited, tooManyDevices, offline, server, keychain, sheet, notAKey, keyRejected
        }

        let kind: Kind
        var retry: Retry?

        var message: String {
            switch kind {
            case .pairCode: return "That code did not work. Codes last five minutes. Get a new one on your computer."
            case .signInCode: return "That sign-in ran out before it finished. Try again."
            case .rateLimited: return "Too many tries. Wait a few minutes, then try again."
            case .tooManyDevices: return "This account already has 10 phones. Remove one at pantessa.com/app/pair."
            case .offline: return "No connection. Check your internet, then try again."
            case .server: return "Pantessa is not answering right now. Try again in a moment."
            case .keychain: return "This iPhone could not save the connection to its Keychain. Try again."
            case .sheet: return "The sign-in page could not open. Try again."
            case .notAKey: return "That does not look like a Pantessa key. A key starts with yf_ and is 67 characters long."
            case .keyRejected: return "Pantessa did not accept that key. Check that it is not paused or revoked, then copy it again."
            }
        }

        var icon: String {
            switch kind {
            case .offline: return "wifi.slash"
            case .rateLimited: return "hourglass"
            case .tooManyDevices: return "iphone.slash"
            default: return "exclamationmark.circle"
            }
        }

        /// What the retry button says, when there is something to retry.
        var retryTitle: String? {
            switch retry {
            case .signIn, .finishSignIn, .pair: return "Try again"
            case nil: return nil
            }
        }
    }

    nonisolated static let removedNotice = "This iPhone was removed from your Pantessa account. Log in again to use it here."
    nonisolated static let signedOutOfflineNotice = "This iPhone is signed out. Remove it at pantessa.com/app/pair when you are back online."
    nonisolated static let keyStoppedNotice = "Your access key stopped working. Log in again to use your account here."

    private(set) var credential: Credential?
    private(set) var method: ConnectMethod?
    private(set) var address: String?
    private(set) var handle: String?
    private(set) var deviceName: String?
    private(set) var isDemo = false

    private(set) var activity: Activity = .idle
    private(set) var problem: Problem?
    /// One sentence shown on the signed-out screen after the site ended the connection.
    private(set) var notice: String?
    /// Goes up when a link opened the app and the connect sheet should be on screen.
    private(set) var attention = 0
    /// A pair code that arrived in a link. It is only offered on the pair screen:
    /// the person presses "Pair" themselves. A link never pairs by itself.
    private(set) var offeredPairCode: String?

    @ObservationIgnored private var attempt: SignInAttempt?
    /// The provider the last sign-in was started on, so "Sign in again" starts the same one.
    @ObservationIgnored private var lastMethod: SignInMethod?
    /// Runs every time this iPhone stops being connected, whatever the cause
    /// (sign out, removed on the site, a dead key): the app clears the account's
    /// watchlists and links there, so every screen lands in one signed-out state.
    @ObservationIgnored var onSignedOut: (@MainActor () -> Void)?
    /// The wallet inside the app, when one was injected (`Features.wallet`).
    /// Signing out resets it. Nil in every build that ships today.
    @ObservationIgnored var native: (any NativeSignIn)?
    @ObservationIgnored private var web: WebSignIn?

    private let api: APIClient
    private let vault: CredentialVault
    private let defaults: UserDefaults

    var isConnected: Bool { credential != nil }
    var isBusy: Bool { activity != .idle }

    /// What goes in the Authorization header. Nil when signed out or showing samples.
    var bearer: String? { isDemo ? nil : credential?.secret }

    /// Changes whenever the connection does, so screens know to load again.
    var connectionID: String? { isDemo ? "demo" : credential?.secret }

    init(api: APIClient = .shared, vault: CredentialVault = KeychainVault(), defaults: UserDefaults = .standard) {
        self.api = api
        self.vault = vault
        self.defaults = defaults
        switch vault.readResult() {
        case .found(let stored):
            if let found = Credential(stored: stored) {
                adoptStored(found)
            } else {
                clearSavedIdentity()
            }
        case .notFound:
            // No saved connection: nothing saved about one may linger. A stale address here
            // would make the wallet refuse a fresh sign-in as "a different wallet".
            clearSavedIdentity()
        case .unavailable:
            // fix2 (verify N1): the Keychain could not be read (locked before first unlock,
            // or another error). Keep everything saved; read again once the phone unlocks.
            unlockObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.credential == nil else { return }
                    if case .found(let stored) = self.vault.readResult(), let found = Credential(stored: stored) {
                        self.adoptStored(found)
                    }
                }
            }
        }
    }

    @ObservationIgnored private var unlockObserver: NSObjectProtocol?

    private func adoptStored(_ found: Credential) {
        credential = found
        if found.isDeviceToken {
            method = defaults.string(forKey: Keys.method).flatMap(ConnectMethod.init) ?? .signedIn
            address = defaults.string(forKey: Keys.address)
            deviceName = defaults.string(forKey: Keys.deviceName)
        } else {
            method = .key
        }
    }

    #if DEBUG
    /// A connected-looking account with nothing saved, for screenshots. See `DebugLaunch`.
    init(demoHandle: String) {
        api = .shared
        vault = MemoryVault()
        defaults = .standard
        credential = .deviceToken("demo")
        method = .signedIn
        address = "0x8f3a41c07d2be95a66f01c2d94e7b35a0c1d2e4f"
        deviceName = "iPhone"
        handle = demoHandle
        isDemo = true
    }

    /// A signed-out account that was just removed on the site, for screenshots (`-accountRemoved YES`).
    init(removedForDebug: Bool) {
        api = .shared
        vault = MemoryVault()
        defaults = .standard
        notice = Self.removedNotice
    }
    #endif

    private enum Keys {
        static let method = "account.method"
        static let address = "account.address"
        static let deviceName = "account.deviceName"
    }

    private var thisDeviceName: String { DeviceName.clean(UIDevice.current.name) }

    // MARK: Sign in on this iPhone

    /// Opens pantessa.com in the system sign-in sheet and waits for it to come
    /// back with a code. Closing the sheet is not an error.
    /// `method` only tells the page which provider to start on (`start=`); the
    /// PKCE challenge, the `state` check and the code swap are the same for all.
    func signIn(_ method: SignInMethod? = nil) async {
        guard !isBusy else { return }
        lastMethod = method
        let attempt = SignInAttempt()
        self.attempt = attempt
        problem = nil
        activity = .waitingForSignIn

        let web = WebSignIn()
        self.web = web
        let outcome = await web.start(
            url: attempt.pageURL(base: Site.apiBase, deviceName: thisDeviceName, start: method),
            callbackScheme: ConnectLink.scheme
        )
        // A link that arrived through the app (not the sheet) may have finished this already.
        guard self.attempt == attempt, activity == .waitingForSignIn else { return }
        self.web = nil

        switch outcome {
        case .callback(let url):
            if let code = ConnectLink(url: url)?.signInCode(for: attempt) {
                await finishSignIn(code: code, verifier: attempt.verifier)
            } else {
                // Not ours: a different state, or not a connect link at all. The code is not used.
                self.attempt = nil
                activity = .idle
                problem = Problem(kind: .signInCode, retry: .signIn)
            }
        case .cancelled:
            self.attempt = nil
            activity = .idle
        case .failed:
            self.attempt = nil
            activity = .idle
            problem = Problem(kind: .sheet, retry: .signIn)
        }
    }

    private func finishSignIn(code: String, verifier: String) async {
        attempt = nil
        problem = nil
        activity = .finishingSignIn
        defer { activity = .idle }
        do {
            let response = try await api.deviceToken(code: code, verifier: verifier, deviceName: thisDeviceName)
            await adopt(response, method: .signedIn)
        } catch {
            problem = Self.problem(for: error, invalid: .signInCode, retry: .finishSignIn(code: code, verifier: verifier))
        }
    }

    // MARK: Pair with a computer

    /// Connects with the code a signed-in computer shows.
    func pair(code raw: String) async {
        guard !isBusy else { return }
        let code = PairCode.clean(raw)
        guard PairCode.isComplete(code) else {
            problem = Problem(kind: .pairCode)
            return
        }
        problem = nil
        activity = .pairing
        defer { activity = .idle }
        do {
            let response = try await api.deviceToken(pairCode: code, deviceName: thisDeviceName)
            await adopt(response, method: .paired)
        } catch {
            problem = Self.problem(for: error, invalid: .pairCode, retry: .pair(code: code))
        }
    }

    /// The pair screen picks up a code a link offered, once.
    func takeOfferedPairCode() -> String? {
        defer { offeredPairCode = nil }
        return offeredPairCode
    }

    // MARK: Links that open the app

    /// Handles `pantessa://connect?code&state` and `pantessa://pair?code`.
    /// Returns false for anything else, and for a connect link this app did not ask for.
    @discardableResult
    func open(_ url: URL) async -> Bool {
        guard let link = ConnectLink(url: url) else { return false }
        switch link {
        case .signIn:
            guard let attempt, let code = link.signInCode(for: attempt) else { return false }
            // The page came back through the app instead of the sheet: close the sheet.
            activity = .finishingSignIn
            web?.cancel()
            web = nil
            attention += 1
            await finishSignIn(code: code, verifier: attempt.verifier)
            return true
        case .pair(let code):
            // Anyone can make a pair link, so a link never pairs by itself: it only
            // fills in the code and the person decides. Already connected: nothing to fill.
            if !isConnected, !isBusy {
                problem = nil
                offeredPairCode = code
            }
            attention += 1
            return true
        }
    }

    #if DEBUG
    /// `-pairCode`: the same path as a pair link, but a malformed code still shows its error.
    func pairFromLaunch(code: String) async {
        attention += 1
        guard !isConnected else { return }
        await pair(code: code)
    }
    #endif

    // MARK: Access key (the older way)

    func connect(key raw: String) async {
        guard !isBusy else { return }
        guard let key = AccessKey.normalized(raw) else {
            problem = Problem(kind: .notAKey)
            return
        }
        problem = nil
        activity = .checkingKey
        defer { activity = .idle }
        do {
            _ = try await api.creatorLinks(key: key)
        } catch APIError.unauthorized {
            problem = Problem(kind: .keyRejected)
            return
        } catch {
            problem = Self.problem(for: error, invalid: .keyRejected, retry: nil)
            return
        }
        guard vault.save(key) else {
            problem = Problem(kind: .keychain)
            return
        }
        clearSavedIdentity()
        address = nil
        deviceName = nil
        handle = nil
        notice = nil
        isDemo = false
        method = .key
        credential = .accessKey(key)
        await refreshIdentity()
    }

    // MARK: Connected

    private func adopt(_ response: AppTokenResponse, method: ConnectMethod) async {
        guard let token = Credential(stored: response.token), token.isDeviceToken else {
            problem = Problem(kind: .server)
            return
        }
        guard vault.save(token.secret) else {
            problem = Problem(kind: .keychain)
            return
        }
        defaults.set(method.rawValue, forKey: Keys.method)
        defaults.set(response.address, forKey: Keys.address)
        defaults.set(thisDeviceName, forKey: Keys.deviceName)
        self.method = method
        address = response.address
        deviceName = thisDeviceName
        handle = nil
        notice = nil
        problem = nil
        isDemo = false
        credential = token
        await refreshIdentity()
    }

    // BEGIN lane wallet-core (squad app-transact): the wallet in the app connected by a
    // signed message (wire B). The same adoption path as signing in and pairing.
    /// Saves a token from `POST /api/app/siwe/token`. True when it is now the connection.
    func adoptWalletToken(_ response: AppTokenResponse) async -> Bool {
        await adopt(response, method: .wallet)
        return credential == Credential(stored: response.token)
    }
    // END lane wallet-core

    /// A sign-in that happened inside the app (`NativeSignIn`, `Features.wallet`)
    /// ends here: the same read-only device token, saved the same way.
    func adoptNative(_ response: AppTokenResponse) async {
        await adopt(response, method: .wallet)
    }

    /// The wallet inside the app is ready: swap it for the device token and connect.
    func finishNative() async {
        guard let native, !isBusy, !isConnected else { return }
        problem = nil
        activity = .finishingSignIn
        defer { activity = .idle }
        do {
            await adoptNative(try await native.deviceToken(deviceName: thisDeviceName))
        } catch is NativeSignInShown {
            // The in-app sign-in shows this one itself, with its details.
        } catch {
            problem = Self.problem(for: error, invalid: .signInCode, retry: nil)
        }
    }

    /// Reads who is connected. A 401 here means the site no longer knows this
    /// iPhone, so the app signs itself out.
    func refreshIdentity() async {
        guard let credential, !isDemo else { return }
        do {
            switch credential {
            case .deviceToken(let token):
                let me = try await api.me(token: token)
                guard self.credential == credential else { return }
                address = me.address
                handle = me.handle
                defaults.set(me.address, forKey: Keys.address)
                if let name = me.device?.name, !name.isEmpty {
                    deviceName = name
                    defaults.set(name, forKey: Keys.deviceName)
                }
            case .accessKey(let key):
                let found = try await api.creatorHandle(key: key)
                guard self.credential == credential else { return }
                handle = found
            }
        } catch APIError.unauthorized {
            guard self.credential == credential else { return }
            connectionEnded()
        } catch {
            // Offline or a server hiccup: keep what we know and try on the next refresh.
        }
    }

    /// The site answered 401 to a read: this iPhone was removed, or the key was
    /// revoked. Forget the credential and say so in one sentence.
    func connectionEnded() {
        guard let credential, !isDemo else { return }
        notice = credential.isDeviceToken ? Self.removedNotice : Self.keyStoppedNotice
        forget()
        // Lane join: the wallet inside the app is NOT signed out here. The site
        // forgot this iPhone, not the person: while the wallet session lives,
        // "Log in again" is one tap (a new signed message, no provider sheet).
        // `signOut()` is the one place that ends the wallet session too.
    }

    /// Tells the site to forget this iPhone first, then forgets the token here.
    /// If the site cannot be reached the phone still signs out, and says the
    /// site may still list it.
    func signOut() async {
        guard activity != .signingOut else { return }
        let leaving = credential
        notice = nil
        problem = nil
        if isDemo {
            // The sample account saved nothing; leave a real saved credential alone.
            isDemo = false
            clearState()
            onSignedOut?()
            return
        }
        var stillListed = false
        if case .deviceToken(let token) = leaving {
            activity = .signingOut
            do {
                try await api.revokeDevice(token: token)
            } catch APIError.unauthorized {
                // The site had already forgotten this iPhone.
            } catch {
                stillListed = true
            }
            activity = .idle
        }
        await native?.signOut()
        forget()
        if stillListed { notice = Self.signedOutOfflineNotice }
    }

    func clearProblem() {
        problem = nil
    }

    /// Runs the retry a problem offers.
    func retry() async {
        guard let retry = problem?.retry else { return }
        switch retry {
        case .signIn: await signIn(lastMethod)
        case .finishSignIn(let code, let verifier): await finishSignIn(code: code, verifier: verifier)
        case .pair(let code): await pair(code: code)
        }
    }

    private func forget() {
        vault.delete()
        clearSavedIdentity()
        clearState()
        onSignedOut?()
    }

    private func clearState() {
        credential = nil
        method = nil
        address = nil
        handle = nil
        deviceName = nil
    }

    private func clearSavedIdentity() {
        defaults.removeObject(forKey: Keys.method)
        defaults.removeObject(forKey: Keys.address)
        defaults.removeObject(forKey: Keys.deviceName)
    }

    private static func problem(for error: Error, invalid: Problem.Kind, retry: Retry?) -> Problem {
        // A dead code cannot be retried: sign in again, or get a new pair code.
        let dead = Problem(kind: invalid, retry: invalid == .signInCode ? .signIn : nil)
        switch error as? APIError {
        case .tooManyDevices: return Problem(kind: .tooManyDevices)
        case .invalidCode, .unauthorized: return dead
        case .http(let status) where status < 500: return dead
        case .rateLimited: return Problem(kind: .rateLimited, retry: retry)
        case .offline: return Problem(kind: .offline, retry: retry)
        default: return Problem(kind: .server, retry: retry)
        }
    }
}
