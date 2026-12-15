import Foundation

// Squad ios-plan, lane run. SEAT: foundation left it empty; lane run fills it in.
// The receipts of finished plans, kept on this phone only. Lane moves reads them for the
// wallet's activity; the runner adds one when a plan is done.

enum PlanLedger {
    /// Newest first, for one wallet.
    static func receipts(for wallet: String) -> [PlanReceipt] { [] }
    static func add(_ receipt: PlanReceipt) {}
}
