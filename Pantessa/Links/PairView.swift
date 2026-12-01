import AVFoundation
import SwiftUI
import UIKit

/// "Pair with your computer": a signed-in computer shows a code at
/// pantessa.com/app/pair, and this iPhone types it or scans it. Typing is
/// first class: the camera is asked for only when the person chooses to scan,
/// and nothing here depends on it.
struct PairView: View {
    @Environment(Account.self) private var account

    @State private var typed: String = {
        #if DEBUG
        return PairCode.display(DebugLaunch.typedCode ?? "")
        #else
        return ""
        #endif
    }()
    @State private var lastSent = ""
    /// A code that came from a link, not from the person's own typing or scanning.
    /// It is never sent by itself: the person presses "Pair".
    @State private var fromLink: String?
    @State private var showScanner = false
    @State private var cameraDenied = false
    @FocusState private var codeFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let hasCamera = AVCaptureDevice.default(for: .video) != nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 20) {
                    Step(number: 1, text: Text("On your computer, open this page and sign in:")) {
                        Text(Site.pairPageLabel)
                            .font(.mono(.body))
                            .foregroundStyle(Palette.text)
                            .textSelection(.enabled)
                    }
                    Step(number: 2, text: Text("Type the code it shows.")) {
                        EmptyView()
                    }
                }

                codeField

                if let fromLink, fromLink == PairCode.clean(typed), account.activity != .pairing {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Check first").kitLabel()
                        Label {
                            Text("This code came from a link. Only pair with a code from your own computer.")
                                .foregroundStyle(Palette.text)
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "hand.raised").foregroundStyle(Palette.magenta)
                        }
                        .font(.ui(.body, weight: .medium))
                        Button { send(force: true) } label: {
                            Text("Pair").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(CutButtonStyle(.primary))
                        .disabled(account.isBusy)
                        .accessibilityLabel("Pair")
                        .accessibilityIdentifier("pair-confirm")
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.surface, in: CutCorner(cut: 12))
                    .overlay(CutCorner(cut: 12).strokeBorder(Palette.magenta, lineWidth: 1.5))
                }

                if account.activity == .pairing {
                    BusyLabel(text: "Connecting this iPhone", tint: Palette.muted)
                        .font(.ui(.subheadline))
                        .foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity)
                } else if let problem = account.problem {
                    ProblemCard(problem: problem)
                }

                scan
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.background)
        .navigationTitle("Pair with your computer")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // No camera (or no permission yet asked): typing is the way, so start there.
            if !hasCamera, account.offeredPairCode == nil, fromLink == nil { codeFocused = true }
        }
        .onChange(of: account.offeredPairCode, initial: true) {
            if let code = account.takeOfferedPairCode() {
                fromLink = code
                lastSent = ""
                codeFocused = false
                typed = PairCode.display(code)
            }
        }
        // A code that did not work is usually one wrong character: put the cursor back.
        .onChange(of: account.problem) {
            if account.problem?.kind == .pairCode { codeFocused = true }
        }
        .sheet(isPresented: $showScanner) {
            ScannerSheet { code in
                showScanner = false
                typed = PairCode.display(code)
            }
        }
    }

    // MARK: Typing

    private var codeField: some View {
        VStack(alignment: .leading, spacing: 10) {
            // ONE real text field (paste, keyboard, VoiceOver and auto-submit work as
            // before). Its own text and caret are clear; the cells underneath draw it.
            TextField("", text: $typed)
                .font(.mono(.title2))
                .multilineTextAlignment(.center)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .submitLabel(.go)
                .focused($codeFocused)
                .foregroundStyle(Color.clear)
                .tint(Color.clear)
                .frame(maxWidth: .infinity, minHeight: 60)
                .background(alignment: .center) {
                    CodeCells(
                        code: PairCode.clean(typed),
                        focused: codeFocused,
                        wrong: account.problem?.kind == .pairCode,
                        reduceMotion: reduceMotion
                    )
                }
                .contentShape(Rectangle())
                .disabled(account.activity == .pairing)
                .accessibilityLabel("Pairing code")
                .accessibilityValue(PairCode.display(typed))
                .accessibilityIdentifier("pair-code")
                .onChange(of: typed) { old, new in
                    codeChanged(from: old, to: new)
                }
                .onChange(of: PairCode.clean(typed).count) { old, new in
                    if new > old { Haptics.lock() }
                }
                .onSubmit { send(force: true) }

            HStack(alignment: .center) {
                Text("A code never has 0, O, 1, I, L or U.")
                    .font(.ui(.footnote))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                PasteButton(payloadType: String.self) { strings in
                    guard let first = strings.first else { return }
                    Task { @MainActor in typed = PairCode.display(first) }
                }
                .labelStyle(.titleOnly)
                .buttonBorderShape(.roundedRectangle(radius: 2))
                .controlSize(.small)
                .tint(Palette.surfaceRaised)
                .foregroundStyle(Palette.text)
            }
        }
    }

    /// Keeps the field to the code's own characters and sends the code by itself
    /// once all 8 are in.
    ///
    /// The field's text is clear (the cells draw the code), so lower case and
    /// the missing dash are left as typed and the text is re-written only when
    /// it holds a stray character or too many. Re-writing it on every key
    /// ("a" to "A") raced the next keystroke and dropped it: "abcd2" became
    /// "ACD2", every time, in the UI test.
    private func codeChanged(from old: String, to new: String) {
        if PairCode.needsRewrite(new) {
            typed = PairCode.display(new)
            return
        }
        if PairCode.clean(new) != PairCode.clean(old), account.activity != .pairing {
            account.clearProblem()
        }
        send(force: false)
    }

    private func send(force: Bool) {
        let code = PairCode.clean(typed)
        guard PairCode.isComplete(code), !account.isBusy else { return }
        // Only the person's own typing, pasting or scanning sends by itself.
        guard force || (code != lastSent && code != fromLink) else { return }
        lastSent = code
        codeFocused = false
        Task { await account.pair(code: code) }
    }

    // MARK: Scanning

    @ViewBuilder
    private var scan: some View {
        if !hasCamera {
            Label("This device has no camera, so type the code. Only pair with a code from your own computer.", systemImage: "camera")
                .font(.ui(.footnote))
                .foregroundStyle(Palette.muted)
        } else if cameraDenied {
            VStack(alignment: .leading, spacing: 10) {
                Text("Pantessa is not allowed to use the camera. Type the code above, or turn the camera on in Settings.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                if let settings = URL(string: UIApplication.openSettingsURLString) {
                    Link("Open Settings", destination: settings)
                        .buttonStyle(CutButtonStyle(.quiet, flush: true))
                }
            }
            .cutCard()
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    startScanning()
                } label: {
                    Label("Scan the code instead", systemImage: "qrcode.viewfinder")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(CutButtonStyle(.secondary))
                .disabled(account.isBusy)
                .accessibilityIdentifier("pair-scan")

                Text("Point the camera at the square code beside it. The camera is used only for this. Only pair with a code from your own computer.")
                    .font(.ui(.footnote))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Asks for the camera only now, when the person chose to scan.
    private func startScanning() {
        codeFocused = false
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            showScanner = true
        case .notDetermined:
            Task {
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                if granted { showScanner = true } else { cameraDenied = true }
            }
        default:
            cameraDenied = true
        }
    }
}

// MARK: - Code cells

/// Eight cut-corner cells in two groups of four. A character lands in its cell like
/// a tile locking: it drops a few points and settles. Drawing only: the text field
/// above owns the text, the keyboard and VoiceOver.
private struct CodeCells: View {
    let code: String
    let focused: Bool
    let wrong: Bool
    let reduceMotion: Bool

    var body: some View {
        let chars = Array(code.prefix(PairCode.length))
        HStack(spacing: 14) {
            group(chars, from: 0)
            group(chars, from: 4)
        }
        .animation(reduceMotion ? nil : Motion.drop, value: chars.count)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func group(_ chars: [Character], from start: Int) -> some View {
        HStack(spacing: 6) {
            ForEach(start..<(start + 4), id: \.self) { i in
                cell(i < chars.count ? chars[i] : nil, isNext: i == chars.count)
            }
        }
    }

    private func cell(_ char: Character?, isNext: Bool) -> some View {
        let shape = CutCorner(cut: 7)
        let filled = char != nil
        let border: Color = wrong ? Palette.magenta : (filled ? Palette.violet : (focused && isNext ? Palette.violet : Palette.line))
        return ZStack {
            shape.fill(filled ? Palette.violet.opacity(0.16) : Palette.surface)
            shape.strokeBorder(border, lineWidth: filled || (focused && isNext) ? 1.5 : 1)
            if let char {
                Text(String(char))
                    .font(.mono(.title2))
                    .foregroundStyle(Palette.text)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .transition(reduceMotion ? .opacity : .offset(y: -14).combined(with: .opacity))
            }
        }
        .frame(maxWidth: 44)
        .frame(height: 56)
    }
}

// MARK: - Camera

private struct ScannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onCode: (String) -> Void

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                QRScanner(onCode: onCode)
                    .ignoresSafeArea()
                Text("Point the camera at the code on your computer")
                    .font(.ui(.subheadline, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.7), in: CutCorner(cut: 8))
                    .padding(.bottom, 32)
            }
            .background(Color.black)
            .navigationTitle("Scan the code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Type it instead") { dismiss() }
                }
            }
        }
    }
}

private struct QRScanner: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerController {
        let controller = ScannerController()
        controller.onCode = onCode
        return controller
    }

    func updateUIViewController(_ controller: ScannerController, context: Context) {}
}

/// Reads QR codes and reports the first one that is a Pantessa pair code.
/// Any other QR is ignored, so pointing at the wrong thing does nothing.
final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: ((String) -> Void)?

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.pantessa.app.scanner")
    private var preview: AVCaptureVideoPreviewLayer?
    private var found = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        guard let camera = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: camera),
              session.canAddInput(input)
        else { return }
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        if output.availableMetadataObjectTypes.contains(.qr) {
            output.metadataObjectTypes = [.qr]
        }

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        preview = layer
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        let session = session
        sessionQueue.async {
            if !session.isRunning { session.startRunning() }
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        let session = session
        sessionQueue.async {
            if session.isRunning { session.stopRunning() }
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !found else { return }
        for object in metadataObjects {
            guard let payload = (object as? AVMetadataMachineReadableCodeObject)?.stringValue,
                  let code = PairCode.fromScan(payload)
            else { continue }
            found = true
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            onCode?(code)
            return
        }
    }
}
