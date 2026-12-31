import SwiftUI
import ScreenCaptureKit
import CaptionCore

@main
struct FloatSubApp: App {
    @StateObject private var session = Session()
    var body: some Scene {
        MenuBarExtra("FloatSub", systemImage: session.busy ? "captions.bubble.fill" : "captions.bubble") {
            Controls(session: session)
        }.menuBarExtraStyle(.window)
    }
}

@MainActor
final class Session: ObservableObject {
    @Published var status = "Ready · Japanese audio"
    @Published var needsPermission = false
    @Published var preparationStarted: Date?
    @Published var busy = false
    @Published var stopping = false
    @Published var source = ""
    @Published var translation = ""
    @Published var preview = false
    let models = Models()
    private var preload: Task<Void, Never>?
    private var runner: Task<Void, Never>?
    private var expiry: Task<Void, Never>?
    private var panel: NSPanel?
    var overlayVisible: Bool { panel?.isVisible == true }
    var overlayPassesClicks: Bool { panel?.ignoresMouseEvents == true }

    init() {
        let args = CommandLine.arguments
        if args.count == 3 && args[1] == "--check-file" {
            Task { await runCheck(file: URL(fileURLWithPath: args[2])) }
        } else if args.count == 2 && args[1] == "--check-capture" {
            Task { await runCheck(file: nil) }
        } else if UserDefaults.standard.bool(forKey: "preloadModels") {
            preload = Task {
                defer { preload = nil }
                guard await models.hasCachedFiles() else { return }
                if !busy {
                    status = "Loading saved models…"
                    preparationStarted = Date()
                }
                do {
                    try await models.prepare { _ in }
                    if !busy { status = "Models ready · Japanese audio" }
                } catch {
                    if !busy { status = "Couldn’t preload models. Press Start to retry." }
                }
                if !busy { preparationStarted = nil }
            }
        }
    }

    func start(english: Bool) {
        guard !busy else { return }
        hide()
        busy = true
        needsPermission = false
        status = "Requesting system audio access…"
        runner = Task {
            let capture = Audio()
            var dialogue = Dialogue()
            var failure: String?
            do {
                let display = try await Audio.requestDisplay()
                try Task.checkCancellation()
                preparationStarted = preparationStarted ?? Date()
                status = "Preparing models…"
                await preload?.value
                try Task.checkCancellation()
                try await models.prepare { [weak self] text in
                    await self?.setStatus(text)
                }
                try Task.checkCancellation()
                preparationStarted = nil
                status = "Starting system audio…"
                try await capture.start(on: display)
                try Task.checkCancellation()
                status = "Listening for Japanese…"
                for try await clip in capture.feed.stream {
                    try Task.checkCancellation()
                    let line = try await models.recognize(clip)
                    guard !line.isEmpty else { continue }
                    try Task.checkCancellation()
                    let output = try await models.translate(dialogue.prompt(for: line, english: english))
                    try Task.checkCancellation()
                    if !output.isEmpty { show(line, output) }
                }
            } catch {
                if !Task.isCancelled {
                    if (error as? SCStreamError)?.code == .userDeclined {
                        needsPermission = true
                        failure = "Allow FloatSub in Screen & System Audio Recording, then quit and reopen FloatSub."
                    } else {
                        failure = error.localizedDescription
                    }
                }
            }
            preparationStarted = nil
            await capture.stop()
            hide()
            busy = false
            stopping = false
            runner = nil
            status = failure ?? "Ready · Japanese audio"
        }
    }

    private func setStatus(_ value: String) { if !stopping { status = value } }

    func stop() {
        stopping = true
        status = "Stopping…"
        hide()
        runner?.cancel()
    }

    func show(_ line: String, _ output: String, sample: Bool = false) {
        expiry?.cancel()
        preview = sample
        source = line
        translation = output
        if panel == nil {
            let frame = (NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800))
            let width = min(frame.width * 0.84, 1000)
            let rect = NSRect(x: frame.midX - width / 2, y: frame.minY + 44, width: width, height: 260)
            let window = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.hidesOnDeactivate = false
            window.isMovableByWindowBackground = true
            window.contentView = NSHostingView(rootView: Caption(session: self))
            window.setFrame(rect, display: false)
            window.setFrameAutosaveName("FloatSubPosition")
            panel = window
        }
        panel?.ignoresMouseEvents = !sample
        panel?.orderFrontRegardless()
        if !sample {
            expiry = Task {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                hide()
            }
        }
    }

    func hide() {
        expiry?.cancel()
        panel?.orderOut(nil)
        preview = false
        source = ""
        translation = ""
    }
}

struct Caption: View {
    @ObservedObject var session: Session
    @AppStorage("bilingual") var bilingual = true
    @AppStorage("size") var size = 32.0
    @AppStorage("opacity") var opacity = 0.76

    var body: some View {
        VStack(spacing: 5) {
            if bilingual {
                Text(session.source).font(.system(size: size * 0.66)).foregroundStyle(.white.opacity(0.82)).lineLimit(2)
            }
            Text(session.translation).font(.system(size: size, weight: .semibold)).lineLimit(3)
        }
        .foregroundStyle(.white)
        .minimumScaleFactor(0.55)
        .multilineTextAlignment(.center)
        .shadow(color: .black, radius: 2, y: 1)
        .padding(.horizontal, 22).padding(.vertical, 12)
        .background(.black.opacity(opacity), in: RoundedRectangle(cornerRadius: 15))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .allowsHitTesting(false)
    }
}

struct Controls: View {
    @ObservedObject var session: Session
    @AppStorage("preloadModels") var preloadModels = false
    @AppStorage("english") var english = false
    @AppStorage("bilingual") var bilingual = true
    @AppStorage("size") var size = 32.0
    @AppStorage("opacity") var opacity = 0.76

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "captions.bubble.fill").foregroundStyle(.teal)
                Text("FloatSub").font(.title2.bold())
                Spacer()
                Text("日本語").foregroundStyle(.secondary)
            }
            Picker("Translate to", selection: $english) {
                Text("简体中文").tag(false)
                Text("English").tag(true)
            }.pickerStyle(.segmented).disabled(session.busy || session.preview)
            Text(session.status).fixedSize(horizontal: false, vertical: true)
            if let start = session.preparationStarted, !session.stopping {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Preparing models")
                    Text(start, style: .timer).monospacedDigit()
                }.font(.caption).foregroundStyle(.secondary)
            }
            if session.needsPermission {
                Link("Open Privacy Settings", destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
            }
            Button {
                if session.busy { session.stop() } else { session.start(english: english) }
            } label: {
                Text(session.busy ? "Stop" : "Start translating").frame(maxWidth: .infinity)
            }.buttonStyle(.borderedProminent).controlSize(.large).disabled(session.stopping)
            Divider()
            Toggle("Load saved models at launch", isOn: $preloadModels)
                .help("Uses several GB of memory. Audio capture waits for Start.")
            Toggle("Show Japanese above translation", isOn: $bilingual)
            Slider(value: $size, in: 18...46, step: 1) { Text("Text size") }
            Slider(value: $opacity, in: 0...1) { Text("Background") }
            Button(session.preview ? "Finish positioning" : "Preview and position") {
                if session.preview { session.hide() }
                else {
                    session.show("ずっと君が帰ってくるのを待っていた。",
                                 english ? "I’ve been waiting for you to come back." : "我一直在等你回来。", sample: true)
                }
            }.disabled(session.busy)
            Text(session.preview ? "Drag the preview to move it." : "First start downloads both models. Live captions let clicks through.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack {
                Text("Whisper Turbo  ·  Qwen3 4B").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }.padding(18).frame(width: 332)
    }
}
