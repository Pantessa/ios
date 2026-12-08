import Foundation
import Testing
import UIKit
@testable import Pantessa

// Squad ios-seamless, lane apps: the ten marks as they are compiled into the app. Each is
// drawn here and measured, so a mark that is replaced, cropped off-centre, or left at a
// size that makes it shout or whisper beside the others fails a test, not a screenshot.
//
// The drawings are the site's (`components/protocol-marks.tsx`), path for path. Only the
// box around each was chosen: a square, the ink in its middle, sized so a wide mark (Aave),
// a tall one (Snapshot) and a solid one (OpenSea) carry the same weight in a row.

private struct Ink {
    /// The ink's box, as shares of the square: 0 to 1.
    let minX, minY, maxX, maxY: Double
    /// The square root of the inked share of the square: 1 would be a full square.
    let weight: Double

    var width: Double { maxX - minX }
    var height: Double { maxY - minY }
}

@MainActor
private func ink(_ name: String, side: Int = 240) throws -> Ink {
    let image = try #require(UIImage(named: name), "no image named \(name)")
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = false
    let size = CGSize(width: side, height: side)
    let drawn = UIGraphicsImageRenderer(size: size, format: format).image { _ in
        image.withRenderingMode(.alwaysOriginal).draw(in: CGRect(origin: .zero, size: size))
    }
    let cg = try #require(drawn.cgImage)
    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    let context = try #require(CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(cg, in: CGRect(origin: .zero, size: size))
    var minX = side, minY = side, maxX = -1, maxY = -1
    var total = 0.0
    for y in 0..<side {
        for x in 0..<side {
            let alpha = Double(pixels[(y * side + x) * 4 + 3]) / 255
            total += alpha
            if alpha > 0.1 {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
    }
    let s = Double(side)
    return Ink(minX: Double(minX) / s, minY: Double(minY) / s, maxX: Double(maxX + 1) / s, maxY: Double(maxY + 1) / s,
               weight: (total / (s * s)).squareRoot())
}

@MainActor
@Suite struct AppMarkTests {
    @Test func everyMarkIsASquareDrawing() throws {
        for app in AppCatalog.all {
            let image = try #require(UIImage(named: app.mark), "\(app.mark)")
            #expect(abs(image.size.width - image.size.height) < 0.01 * image.size.width, "\(app.id): \(image.size)")
        }
    }

    @Test func everyMarkSitsInTheMiddleOfItsSquare() throws {
        for app in AppCatalog.all {
            let ink = try ink(app.mark)
            #expect(abs((ink.minX + ink.maxX) / 2 - 0.5) < 0.02, "\(app.id) is off centre across: \(ink.minX) to \(ink.maxX)")
            #expect(abs((ink.minY + ink.maxY) / 2 - 0.5) < 0.02, "\(app.id) is off centre down: \(ink.minY) to \(ink.maxY)")
        }
    }

    @Test func noMarkIsCutByItsSquareOrLostInIt() throws {
        for app in AppCatalog.all {
            let ink = try ink(app.mark)
            // Inside the square on every side, and filling most of it one way or the other.
            #expect(ink.minX >= 0.004 && ink.minY >= 0.004 && ink.maxX <= 0.996 && ink.maxY <= 0.996, "\(app.id) touches its square")
            let longest = max(ink.width, ink.height)
            #expect(longest >= 0.80 && longest <= 0.98, "\(app.id) spans \(longest) of its square")
        }
    }

    @Test func theMarksCarryTheSameWeight() throws {
        // Before the boxes were chosen the range was 0.43 (Snapshot) to 0.79 (OpenSea): the
        // disc shouted and the bolt and the drop were lost. Now every mark is in one band.
        var weights: [String: Double] = [:]
        for app in AppCatalog.all { weights[app.id] = try ink(app.mark).weight }
        for (id, weight) in weights {
            #expect(weight >= 0.44 && weight <= 0.68, "\(id) weighs \(weight)")
        }
        let heaviest = try #require(weights.values.max()), lightest = try #require(weights.values.min())
        #expect(heaviest / lightest < 1.5, "heaviest \(heaviest), lightest \(lightest)")
    }

    @Test func theMarksAreTheOnesTheyClaimToBe() throws {
        // The shape of each, roughly: a mark swapped for another's file changes these.
        let aave = try ink("app-aave"), lido = try ink("app-lido"), near = try ink("app-near")
        let cow = try ink("app-cow"), snapshot = try ink("app-snapshot"), opensea = try ink("app-opensea")
        #expect(aave.width / aave.height > 1.7)             // the ghost's arc is nearly twice as wide as tall
        #expect(cow.width / cow.height > 1.3)               // the cow's head is wide
        #expect(lido.height / lido.width > 1.3)             // the drop is tall
        #expect(snapshot.height / snapshot.width > 1.15)    // the bolt is tall
        #expect(abs(near.width - near.height) < 0.02)       // the N is square
        #expect(abs(opensea.width - opensea.height) < 0.02) // the ship's disc is round
        #expect(opensea.weight > near.weight)               // and it is the most solid of them
    }

    @Test func aMarkIsATemplateSoItTakesTheTextColour() throws {
        for app in AppCatalog.all {
            let image = try #require(UIImage(named: app.mark))
            #expect(image.renderingMode == .alwaysTemplate, "\(app.id)")
        }
    }

    @Test func theSquareLeavesRoomAroundTheDrawing() {
        // At 20 points the drawing's box is still 13 points: under that a mark is a smudge.
        #expect(20 * (1 - 2 * AppMark.margin) >= 13)
        #expect(AppMark.margin >= 0.12)
    }
}

/// Which of the site's apps the phone shows, and which it leaves out on purpose.
@Suite struct AppCatalogCoverageTests {
    /// `lib/home-apps.ts HOME_APPS` on 2026-12-08: the apps a person can pick on the site.
    private let home = ["uniswap-free", "robinhood-free", "hyperliquid-free", "cow-free", "aave", "morpho-free", "lido-free",
                        "near-intents", "opensea-free", "snapshot-free", "yeetful-tool-wallet"]
    /// The free MCP services (`free-mcps/services`) on the same day.
    private let services = ["aave", "cow", "hands", "hyperliquid", "lido", "morpho", "near-intents", "opensea", "robinhood",
                            "snapshot", "uniswap", "yeetful-tool-funding", "yeetful-tool-wallet"]

    @Test func everyAppThePersonCanPickOnTheSiteIsHereButTheWallet() {
        for slug in home where slug != "yeetful-tool-wallet" {
            #expect(AppCatalog.app(slug: slug) != nil, "\(slug) has no app on the phone")
        }
        // The site's wallet app is the Wallet tab itself.
        #expect(AppCatalog.app(slug: "yeetful-tool-wallet") == nil)
        #expect(AppCatalog.all.count == home.count - 1)
    }

    @Test func theThreeServicesLeftOutAreToolsNotApps() {
        // `hands` is the door for other people's agents, `yeetful-tool-funding` plans a
        // funding route inside an answer, `yeetful-tool-wallet` is the Wallet tab. None is
        // an app a person picks, so none has a mark in the strip.
        let shown = services.filter { service in AppCatalog.all.contains { $0.slugs.contains { $0.hasPrefix(service) } || $0.id == service } }
        #expect(Set(services).subtracting(shown) == ["hands", "yeetful-tool-funding", "yeetful-tool-wallet"])
        #expect(shown.count == AppCatalog.all.count)
    }
}
