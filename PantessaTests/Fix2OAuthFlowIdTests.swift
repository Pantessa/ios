import Foundation
import Testing
@testable import Pantessa

// Lane fix2 (verify 3b / B2): with a pending flow id, a callback reaches the SDK only
// when it carries exactly one `flow_id` (exact name) equal to it.

@MainActor @Suite struct Fix2OAuthFlowIdTests {
    private func reachesSDK(_ query: String, pendingFlow: String? = "f1") async -> Int {
        let backend = FakeBackend()
        backend.oauthFlow = pendingFlow
        let clockNow = Date(timeIntervalSince1970: 1_800_000_000)
        let wallet = AppWallet(isOn: { true }, makeBackend: { backend }, now: { clockNow }, knownAddress: { nil })
        await wallet.signIn(.google)
        #expect(wallet.pendingOAuth?.flowId == pendingFlow)
        await wallet.handleOAuthCallback(URL(string: "\(Bundle.main.bundleIdentifier!)://cdp-oauth-callback?\(query)")!)
        return backend.callbacks
    }

    @Test func missingFlowIdIsDropped() async { #expect(await reachesSDK("code=c") == 0) }
    @Test func upperCaseNameIsDropped() async { #expect(await reachesSDK("FLOW_ID=f1&code=c") == 0) }
    @Test func camelCaseNameIsDropped() async { #expect(await reachesSDK("flowId=f1&code=c") == 0) }
    @Test func encodedNameIsNotAnExactMatchUnlessDecodedEqual() async {
        // `flow%5Fid` decodes to `flow_id`; with the wrong value it is dropped.
        #expect(await reachesSDK("flow%5Fid=evil&code=c") == 0)
    }
    @Test func duplicateIdsAreDropped() async {
        #expect(await reachesSDK("flow_id=f1&flow_id=evil&code=c") == 0)
        #expect(await reachesSDK("flow_id=f1&flow_id=f1&code=c") == 0)
    }
    @Test func wrongIdIsDropped() async { #expect(await reachesSDK("flow_id=evil&code=c") == 0) }
    @Test func emptyIdIsDropped() async { #expect(await reachesSDK("flow_id=&code=c") == 0) }
    @Test func rightIdIsHonoured() async { #expect(await reachesSDK("flow_id=f1&code=c") == 1) }

    /// No id in hand (the SDK returned nothing that looks like one): the pending-marker rule as before.
    @Test func withoutAFlowIdTheMarkerRuleStands() async {
        #expect(await reachesSDK("code=c", pendingFlow: nil) == 1)
    }
}
