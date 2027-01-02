import SwiftUI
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

/// A language name in the language the app is shown in.
private func shownName(_ code: String) -> String {
    CaptionLanguage.displayName(code, in: Bundle.main.preferredLocalizations.first ?? "en")
}

/// A speech pack that is not on this Mac and can't be downloaded now. Only the first use needs the internet.
struct MissingPack: LocalizedError {
    let language: String
    var message: LocalizedStringResource { "\(shownName(language)) isn’t downloaded yet. Connect to the internet once to get it." }
    var errorDescription: String? { String(localized: message) }
}

@MainActor
final class Session: ObservableObject {
    @Published var status: LocalizedStringResource = "Ready"
    @Published var needsPermission = false
    @Published var preparationStarted: Date?
    @Published var busy = false
    @Published var stopping = false
    @Published var captions = Captions()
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
        if args.count == 5 && args[1] == "--replay-file" {
            Task { await replay(URL(fileURLWithPath: args[2]), input: args[3], output: args[4]) }
        } else if args.count == 5 && args[1] == "--check-file" {
            Task { await runCheck(file: URL(fileURLWithPath: args[2]), input: args[3], outputs: [args[4]]) }
        } else if args.count == 3 && args[1] == "--check-file" {
            Task { await runCheck(file: URL(fileURLWithPath: args[2])) }
        } else if args.count == 2 && args[1] == "--check-capture" {
            Task { await runCheck(file: nil) }
        } else if UserDefaults.standard.bool(forKey: "preloadModels") {
            preload = Task {
                defer { preload = nil }
                let prefs = UserDefaults.standard
                let code = prefs.string(forKey: "spokenLanguage") ?? "ja"
                let source = CaptionLanguage.spoken.first { $0.id == code }?.id
                let output = prefs.string(forKey: "subtitleLanguage") ?? CaptionLanguage.firstSubtitles(for: Locale.preferredLanguages)
                if !busy {
                    status = "Loading saved models…"
                    preparationStarted = Date()
                }
                do {
                    _ = try await models.session(source: source, translate: output != "original" && output != source, preload: true) { _ in }
                    if !busy { status = "Models ready" }
                } catch {
                    if !busy { status = "Couldn’t preload models. Press Start to retry." }
                }
                if !busy { preparationStarted = nil }
            }
        }
    }

    func start(source: CaptionLanguage?, target: CaptionLanguage?, translateDrafts: Bool) {
        guard !busy else { return }
        hide()
        busy = true
        needsPermission = false
        status = "Requesting system audio access…"
        runner = Task {
            let capture = Audio()
            var failure: LocalizedStringResource?
            var silence: Task<Void, Error>?
            do {
                try await Audio.requestAccess()
                try Task.checkCancellation()
                preparationStarted = preparationStarted ?? Date()
                status = "Preparing models…"
                await preload?.value
                try Task.checkCancellation()
                capture.streaming = try await models.session(source: source?.id, translate: target != nil && target?.id != source?.id) { [weak self] text in
                    await self?.setStatus(text)
                }
                try Task.checkCancellation()
                preparationStarted = nil
                status = "Starting system audio…"
                try await capture.start()
                try Task.checkCancellation()
                let listening: LocalizedStringResource = source.map { "Listening for \(shownName($0.id))…" } ?? "Detecting language…"
                status = listening
                silence = Task { [weak self] in
                    try await Task.sleep(for: .seconds(6))
                    guard !capture.heardSound else { return }
                    // macOS reports no error when access is off. The sound is only silent.
                    self?.needsPermission = true
                    self?.setStatus("No sound yet. If something is playing, allow FloatSub in Screen & System Audio Recording, then quit and reopen it.")
                    while !capture.heardSound { try await Task.sleep(for: .milliseconds(500)) }
                    self?.needsPermission = false
                    self?.setStatus(listening)
                }
                try await present(capture, source: source, target: target, translateDrafts: translateDrafts) { change in
                    self.update(change)
                }
            } catch {
                if !Task.isCancelled {
                    failure = "\(error.localizedDescription)"
                }
            }
            preparationStarted = nil
            silence?.cancel()
            needsPermission = false
            await capture.stop()
            hide()
            busy = false
            stopping = false
            runner = nil
            status = failure ?? "Ready"
        }
    }

    func present(_ capture: Audio, source: CaptionLanguage?, target: CaptionLanguage?, translateDrafts: Bool,
                 update: ((inout Captions) -> Void) -> Void) async throws {
        var dialogue = Dialogue()
        var showingDraft = false
        var detected: String?
        var missing: String?
        try await CaptionPipeline.run(recognize: { [streaming = capture.streaming] in
            try await streaming?.next()
        }) { line in
            if let pack = line.missing {
                status = pack.message
                // Once over the video is enough. The menu keeps saying it until captions return.
                if missing != pack.language { update { $0 = Captions(notice: String(localized: pack.message)) } }
                missing = pack.language
                detected = nil
                showingDraft = false
                return
            }
            let clip = line.clip
            let outdated = line.outdated
            let text = line.newest?() ?? line.text
            // The finished line had no words, so any draft of it was only noise.
            if clip.finished && text.isEmpty && showingDraft {
                showingDraft = false
                update { $0.discard() }
            }
            guard clip.accepts(text), !outdated() else { return }
            missing = nil
            if source == nil && (clip.finished || detected != line.language) {
                detected = line.language
                status = "Detected · \(shownName(line.language))"
            }
            let action = dialogue.action(for: text, source: line.language, target: target,
                                         finished: clip.finished, translateDrafts: translateDrafts)
            update { $0.hear(text, translating: action != .original) }
            let updatingDraft = showingDraft && translateDrafts
            showingDraft = !clip.finished
            if case .translate(let prompt) = action {
                for try await translation in models.translate(prompt, updatingDraft: updatingDraft, unless: outdated) {
                    try Task.checkCancellation()
                    guard !outdated() else { break }
                    if clip.finished && translation.complete { dialogue.translated(translation.text) }
                    // A partial translation can invert a sentence before its last token.
                    if translateDrafts || translation.complete {
                        update {
                            $0.translate(translation.text, complete: translation.complete,
                                         draftTarget: clip.finished ? nil : target)
                        }
                    }
                }
                try Task.checkCancellation()
            }
            if clip.finished { update { $0.finish() } }
        }
    }

    private func setStatus(_ value: LocalizedStringResource) { if !stopping { status = value } }

    func stop() {
        stopping = true
        status = "Stopping…"
        hide()
        runner?.cancel()
    }

    func show(_ line: String, _ output: String, sample: Bool = false) {
        update(sample: sample) { $0 = Captions(source: line, translation: output) }
    }

    private func update(sample: Bool = false, _ change: (inout Captions) -> Void) {
        change(&captions)
        guard !captions.isEmpty else { return hide() }
        expiry?.cancel()
        preview = sample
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
        captions = Captions()
    }
}

struct Caption: View {
    @ObservedObject var session: Session
    @AppStorage("bilingual") var bilingual = true
    @AppStorage("size") var size = 32.0
    @AppStorage("opacity") var opacity = 0.76

    // With the original hidden, there is nothing to show until the first translated word.
    private var blank: Bool {
        session.captions.previous.isEmpty && session.captions.translation.isEmpty && !bilingual
    }

    var body: some View {
        // Aligned to the left, so words already on screen stay still while the line grows.
        VStack(alignment: .leading, spacing: 5) {
            if !session.captions.previous.isEmpty {
                Text(session.captions.previous).font(.system(size: size * 0.66)).foregroundStyle(.white.opacity(0.55)).lineLimit(2)
            }
            if bilingual && !session.captions.source.isEmpty {
                Text(session.captions.source).font(.system(size: size * 0.66)).foregroundStyle(.white.opacity(0.82)).lineLimit(2)
            }
            if !session.captions.translation.isEmpty {
                Text(session.captions.translation).font(.system(size: size, weight: .semibold)).lineLimit(3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .minimumScaleFactor(0.55)
        .multilineTextAlignment(.leading)
        .shadow(color: .black, radius: 2, y: 1)
        .padding(.horizontal, 22).padding(.vertical, 12)
        .background(.black.opacity(opacity), in: RoundedRectangle(cornerRadius: 15))
        .opacity(blank ? 0 : 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .allowsHitTesting(false)
    }
}

struct Controls: View {
    @ObservedObject var session: Session
    @AppStorage("preloadModels") var preloadModels = false
    @AppStorage("spokenLanguage") var spokenCode = "ja"
    @AppStorage("translateDrafts") var translateDrafts = Dialogue.defaultTranslateDrafts
    @AppStorage("subtitleLanguage") var subtitleCode = CaptionLanguage.firstSubtitles(for: Locale.preferredLanguages)
    private var spoken: CaptionLanguage? { CaptionLanguage.spoken.first { $0.id == spokenCode } }
    private var target: CaptionLanguage? { CaptionLanguage.subtitles.first { $0.id == subtitleCode } }
    @AppStorage("bilingual") var bilingual = true
    @AppStorage("size") var size = 32.0
    @AppStorage("opacity") var opacity = 0.76

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "captions.bubble.fill").foregroundStyle(.teal)
                Text("FloatSub").font(.title2.bold())
                Spacer()
                Text("On device").foregroundStyle(.secondary)
            }
            Group {
                Picker("Audio", selection: $spokenCode) {
                    Text("Auto-detect").tag("auto")
                    ForEach(CaptionLanguage.spoken) { Text(shownName($0.id)).tag($0.id) }
                }
                Picker("Subtitles", selection: $subtitleCode) {
                    Text("Original").tag("original")
                    ForEach(CaptionLanguage.subtitles) { Text(shownName($0.id)).tag($0.id) }
                }
            }.onAppear { if spoken == nil { spokenCode = "auto" } }.pickerStyle(.menu).disabled(session.busy || session.preview)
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
                if session.busy { session.stop() } else { session.start(source: spoken, target: target, translateDrafts: translateDrafts) }
            } label: {
                Text(session.busy ? "Stop" : "Start captions").frame(maxWidth: .infinity)
            }.buttonStyle(.borderedProminent).controlSize(.large).disabled(session.stopping)
            Divider()
            Toggle("Load saved models at launch", isOn: $preloadModels)
                .help("Uses several GB of memory. Audio capture waits for Start.")
            Toggle("Show original above translation", isOn: $bilingual)
            Toggle("Translate unfinished phrases", isOn: $translateDrafts)
                .disabled(session.busy || target == nil || spoken?.id == target?.id)
                .help("Faster translations can change meaning as more words arrive.")
            Slider(value: $size, in: 18...46, step: 1) { Text("Text size") }
            Slider(value: $opacity, in: 0...1) { Text("Background") }
            Button(session.preview ? "Finish positioning" : "Preview and position") {
                if session.preview { session.hide() }
                else {
                    let sample = spoken ?? (target?.id == "ja" ? .english : .japanese)
                    let output = target?.sample ?? sample.sample
                    session.show(output == sample.sample ? "" : sample.sample, output, sample: true)
                }
            }.disabled(session.busy)
            Text(session.preview ? "Drag the preview to move it." : "Choose a specific audio language for short phrases. Live captions let clicks through.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack {
                Text("On-device translation · Qwen3 4B").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }.padding(18).frame(width: 360)
    }
}
