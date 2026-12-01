#if DEBUG
import SwiftUI

/// Every piece of the TESSERA kit on one screen, for the founder and the other
/// lanes. Debug builds only:
///
///     xcrun simctl launch <udid> com.pantessa.app -kitGallery YES
///     xcrun simctl launch <udid> com.pantessa.app -kitGallery YES -kitScroll Tiles
/// (`-kitScroll` opens scrolled to a section: Buttons, Tiles, Loader, …)
struct KitGallery: View {
    @State private var assembled = true
    @State private var seed: UInt64 = 1
    @State private var launchKey = 0

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    section("Type") {
                        Text("The live market you can act on.")
                            .font(.display(30))
                        Text("Body in Geist. Every price is a button: press it and Pantessa builds the trade.")
                            .font(.ui(.body))
                        Text("Headline in Geist 600").font(.ui(.headline, weight: .semibold))
                        Text("Footnote in Geist 500").font(.ui(.footnote)).foregroundStyle(Palette.muted)
                        Text("$62,704.70  +1.34%  −0.42%  0.00004 … ·").font(.mono(.title3))
                        Text("Mono caption 12:34 · 1,024").font(.mono(.caption))
                    }

                    section("Buttons") {
                        Button {} label: { Text("Open in pantessa.com").frame(maxWidth: .infinity) }
                            .buttonStyle(CutButtonStyle(.primary))
                        Button {} label: { Text("Connect a phone").frame(maxWidth: .infinity) }
                            .buttonStyle(CutButtonStyle(.secondary))
                        HStack {
                            Button("Primary") {}.buttonStyle(CutButtonStyle())
                            Button("Secondary") {}.buttonStyle(CutButtonStyle(.secondary))
                            Button("Quiet") {}.buttonStyle(CutButtonStyle(.quiet))
                        }
                        HStack {
                            Button("Primary") {}.buttonStyle(CutButtonStyle())
                            Button("Secondary") {}.buttonStyle(CutButtonStyle(.secondary))
                            Button("Quiet") {}.buttonStyle(CutButtonStyle(.quiet))
                        }
                        .disabled(true)
                        Text("Second row: disabled. Press any button to see its pressed state.")
                            .font(.ui(.footnote)).foregroundStyle(Palette.muted)
                    }

                    section("Card, labels, Delta") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Bitcoin · BTC").kitLabel()
                            Text("$62,704.70").font(.mono(.largeTitle, weight: .semibold))
                            HStack(spacing: 16) {
                                Delta(1.34)
                                Delta(-0.42)
                                Delta(0)
                                Delta(nil)
                            }
                        }
                        .cutCard()
                        HStack(spacing: 10) {
                            Text("Picked").font(.ui(.subheadline, weight: .semibold))
                                .padding(.horizontal, 14).frame(minHeight: 36)
                                .background(Palette.violet.opacity(0.16), in: CutCorner(cut: 7))
                                .overlay(CutCorner(cut: 7).strokeBorder(Palette.violet, lineWidth: 1))
                            Text("CutCorner(cut: 7) as a picked state").font(.ui(.footnote)).foregroundStyle(Palette.muted)
                        }
                    }

                    section("Tiles") {
                        HStack(spacing: 6) {
                            ForEach(Array(Palette.tileSweep.enumerated()), id: \.offset) { _, color in
                                Tile(color, size: 36)
                            }
                            Tile(Palette.tileDim, size: 36)
                        }
                        HStack(spacing: 6) {
                            Tile(Palette.violet, size: 24)
                            Tile(Palette.magenta, size: 24)
                            Text("Any colour; non-sweep colours shade themselves").font(.ui(.footnote)).foregroundStyle(Palette.muted)
                        }
                    }

                    section("Mosaic (tap to re-assemble)") {
                        MosaicView(columns: 10, rows: 5, assembled: assembled, seed: seed)
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if assembled { seed &+= 1 } else { assembled = true }
                            }
                        HStack {
                            Button(assembled ? "Clear" : "Assemble") { assembled.toggle() }
                                .buttonStyle(CutButtonStyle(.secondary))
                            Text("seed \(seed)").font(.mono(.caption)).foregroundStyle(Palette.muted)
                        }
                        MosaicView(columns: 6, rows: 2, palette: [Palette.violet, Palette.magenta], seed: 3)
                            .frame(height: 40)
                    }

                    section("Loader") {
                        HStack(spacing: 24) {
                            MosaicLoader()
                            MosaicLoader(size: 28)
                            Text("In place of a spinner").font(.ui(.footnote)).foregroundStyle(Palette.muted)
                        }
                    }

                    section("Launch moment") {
                        LaunchMosaic().id(launchKey)
                            .frame(height: 220)
                            .clipShape(CutCorner(cut: 12))
                        Button("Replay") { launchKey += 1 }.buttonStyle(CutButtonStyle(.quiet))
                    }
                }
                .padding(16)
            }
            .onAppear {
                if let target = UserDefaults.standard.string(forKey: "kitScroll") {
                    proxy.scrollTo(target, anchor: .top)
                }
            }
            }
            .background(Palette.background)
            .navigationTitle("Kit")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).kitLabel()
                .id(String(title.prefix { $0.isLetter }))
            Rectangle().fill(Palette.hairline).frame(height: 1)
            content()
        }
    }
}

#Preview { KitGallery() }
#endif
