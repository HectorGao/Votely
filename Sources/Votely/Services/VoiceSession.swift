import AVFoundation
import Observation
import os
import Speech

/// The converter has a single writer (the audio tap). The only cross-thread
/// outputs are immutable analyzer buffers and the level callback.
final class AudioFeed: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let next: AsyncStream<AnalyzerInput>.Continuation
    private let meter: @Sendable (Float) -> Void
    private let failed: @Sendable () -> Void

    init(format: AVAudioFormat, output: AVAudioFormat,
         next: AsyncStream<AnalyzerInput>.Continuation,
         meter: @escaping @Sendable (Float) -> Void, failed: @escaping @Sendable () -> Void) throws {
        guard format.channelCount > 0, format.sampleRate > 0,
              let converter = AVAudioConverter(from: format, to: output) else { throw VoiceIssue.format }
        converter.primeMethod = .none
        self.converter = converter
        self.next = next
        self.meter = meter
        self.failed = failed
    }

    func install(on node: AVAudioInputNode) throws {
        // SDK 26 has no read-only tap type. Check the module at compile time
        // as well as the OS at runtime so the same source builds with both SDKs.
        #if canImport(AVFAudio, _version: 794.210)
        if #available(macOS 27, *) {
            try node.installAudioTap(onBus: 0, bufferSize: 2048, format: nil) { [self] buffer, _ in
                push(AVAudioPCMBuffer(copying: buffer))
            }
            return
        }
        #endif
        node.installTap(onBus: 0, bufferSize: 2048, format: nil) { @Sendable [self] buffer, _ in
            push(buffer)
        }
    }

    func push(_ buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0 else { return }
        if let samples = buffer.floatChannelData?.pointee {
            var energy: Float = 0
            for index in 0..<Int(buffer.frameLength) { energy += samples[index] * samples[index] }
            let rms = sqrt(energy / Float(buffer.frameLength))
            meter(min(1, max(0, (20 * log10(max(0.00001, rms)) + 55) / 48)))
        }
        let capacity = ceil(Double(buffer.frameLength) * converter.outputFormat.sampleRate / buffer.format.sampleRate)
        guard let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat,
                                            frameCapacity: AVAudioFrameCount(capacity) + 128) else {
            failed()
            return
        }
        // The converter may pull more than once. Hand a buffer to exactly
        // one callback, even with SDKs that mark the input block @Sendable.
        let input = OSAllocatedUnfairLock<AVAudioPCMBuffer?>(uncheckedState: buffer)
        var problem: NSError?
        let status = converter.convert(to: output, error: &problem) { _, flag in
            let chunk = input.withLockUnchecked { pending in
                defer { pending = nil }
                return pending
            }
            flag.pointee = chunk == nil ? .noDataNow : .haveData
            return chunk
        }
        if problem != nil || status == .error { failed(); return }
        if output.frameLength > 0 { next.yield(AnalyzerInput(buffer: output)) }
    }
}

enum VoiceIssue: LocalizedError {
    case unsupported, model, microphone, format, empty

    var errorDescription: String? {
        switch self {
        case .unsupported: "本机暂不支持普通话转写，可直接键入。"
        case .model: "需要先准备中文语音资源。下载时不会打开麦克风。"
        case .microphone: "麦克风未开启。可在系统设置中允许，或直接键入。"
        case .format: "未收到有效的声音输入，请检查麦克风后重试。"
        case .empty: "没有听清，试着靠近麦克风再说一次。"
        }
    }
}

@MainActor
private final class Transcription {
    private let analyzer: SpeechAnalyzer
    private let transcriber: SpeechTranscriber
    private let pipe = AsyncStream<AnalyzerInput>.makeStream()
    private var listener: Task<String, Error>?

    init(module: SpeechTranscriber) {
        transcriber = module
        analyzer = SpeechAnalyzer(modules: [module])
    }

    func start(format: AVAudioFormat, partial: @escaping @MainActor (String) -> Void,
               meter: @escaping @Sendable (Float) -> Void,
               failure: @escaping @Sendable () -> Void) async throws -> AudioFeed {
        guard let output = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw VoiceIssue.format
        }
        let feed = try AudioFeed(format: format, output: output, next: pipe.continuation, meter: meter, failed: failure)
        try Task.checkCancellation()
        listener = Task { [transcriber] in
            var final = ""
            var current = ""
            do {
                for try await part in transcriber.results {
                    let fragment = String(part.text.characters)
                    current = final + fragment
                    if part.isFinal { final = current }
                    partial(current)
                }
                return current.trimmingCharacters(in: .whitespacesAndNewlines)
            } catch {
                if !Task.isCancelled { failure() }
                throw error
            }
        }
        try await analyzer.start(inputSequence: pipe.stream)
        return feed
    }

    func finish() async throws -> String {
        pipe.continuation.finish()
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        let value = try await listener?.value ?? ""
        guard !value.isEmpty else { throw VoiceIssue.empty }
        return value
    }

    func cancel() {
        pipe.continuation.finish()
        listener?.cancel()
        Task { [analyzer] in await analyzer.cancelAndFinishNow() }
    }
}

@MainActor @Observable
final class VoiceSession {
    enum Phase { case ready, preparing, listening, finishing, downloading }
    enum Remedy { case none, microphone, model }
    private(set) var phase: Phase = .ready
    private(set) var transcript = ""
    private(set) var level: Float = 0
    private var messageKey: String?
    var message: String? { messageKey.map { L($0) } }
    private(set) var remedy: Remedy = .none
    private(set) var held = false

    @ObservationIgnored var onResult: ((String, Bool) -> Void)?
    @ObservationIgnored var onTransition: (() -> Void)?
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var pipeline: Transcription?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var ticket = UUID()
    #if DEBUG
    enum TestSource { case unavailable(VoiceIssue), audio(URL) }
    @ObservationIgnored var testSource: TestSource?
    #endif

    static func module() async throws -> (SpeechTranscriber, Locale) {
        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "zh-CN")) else {
            throw VoiceIssue.unsupported
        }
        return (SpeechTranscriber(locale: locale, preset: .progressiveTranscription), locale)
    }

    private func set(_ newPhase: Phase) {
        phase = newPhase
        onTransition?()
    }

    func begin(held: Bool) {
        guard phase == .ready else { return }
        clearMessage()
        self.held = held
        transcript = ""
        let current = UUID()
        ticket = current
        set(.preparing)
        work = Task { [self] in
            do {
                let (module, locale) = try await Self.module()
                let status = await AssetInventory.status(forModules: [module])
                // A system-shared model may be usable before this bundle reserves it.
                // Confirm by starting the analyzer. Never download implicitly here.
                let local = await SpeechTranscriber.installedLocales.contains(locale)
                guard status == .installed || local else { throw VoiceIssue.model }
                try Task.checkCancellation()
                #if DEBUG
                if let testSource {
                    // The isolated app uses the real recognizer and finish path
                    // but never requests hardware access, even on fixture errors.
                    switch testSource {
                    case .unavailable(let issue): throw issue
                    case .audio(let url):
                        let session = Transcription(module: module)
                        pipeline = session
                        try await Self.stream(url, into: session) { [weak self] value in
                            if self?.ticket == current { self?.transcript = value }
                        }
                        guard !Task.isCancelled, ticket == current else { session.cancel(); return }
                        set(.listening)
                        return
                    }
                }
                #endif
                let permission = AVCaptureDevice.authorizationStatus(for: .audio)
                let allowed = permission == .notDetermined
                    ? await AVCaptureDevice.requestAccess(for: .audio) : permission == .authorized
                guard allowed else { throw VoiceIssue.microphone }
                try Task.checkCancellation()
                guard current == ticket else { return }

                let input = AVAudioEngine()
                let node = input.inputNode
                let format = node.outputFormat(forBus: 0)
                guard format.channelCount > 0 && format.sampleRate > 0 else { throw VoiceIssue.format }
                let session = Transcription(module: module)
                pipeline = session
                let feed = try await session.start(format: format) { [weak self] text in
                    if self?.ticket == current { self?.transcript = text }
                } meter: { [weak self] value in
                    Task { @MainActor in
                        if self?.ticket == current { self?.level = value }
                    }
                } failure: { [weak self] in
                    Task { @MainActor in
                        if self?.ticket == current { self?.fail(VoiceIssue.format) }
                    }
                }
                guard !Task.isCancelled, ticket == current else { session.cancel(); return }
                try feed.install(on: node)
                engine = input
                input.prepare()
                try input.start()
                set(.listening)
                timeout = Task {
                    try? await Task.sleep(for: .seconds(90))
                    if !Task.isCancelled, ticket == current { finish() }
                }
            } catch {
                if current == ticket { fail(error) }
            }
        }
    }

    func finish() {
        if phase == .preparing {
            cancel()
            messageKey = "准备好后再说一次，看到橙色指示灯时开始口述。"
            onTransition?()
            return
        }
        guard phase == .listening, let pipeline else { return }
        stopInput()
        set(.finishing)
        let current = ticket
        timeout = Task {
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled, ticket == current { fail(VoiceIssue.format) }
        }
        work = Task {
            do {
                let result = try await pipeline.finish()
                guard ticket == current else { return }
                timeout?.cancel()
                self.pipeline = nil
                let autoSave = held
                held = false
                ticket = UUID()
                transcript = ""
                set(.ready)
                onResult?(result, autoSave)
            } catch {
                if ticket == current { fail(error) }
            }
        }
    }

    func clearMessage() { messageKey = nil; remedy = .none }

    private func stopInput() {
        timeout?.cancel()
        if let engine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        engine = nil
        level = 0
    }

    func cancel() {
        ticket = UUID()
        stopInput()
        work?.cancel()
        pipeline?.cancel()
        pipeline = nil
        transcript = ""
        held = false
        set(.ready)
    }

    private func fail(_ error: Error) {
        let partial = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        cancel()
        if !partial.isEmpty { onResult?(partial, false) }
        if let issue = error as? VoiceIssue {
            messageKey = issue.errorDescription
            if issue == .model { remedy = .model }
            if issue == .microphone { remedy = .microphone }
        } else {
            remedy = .model
            messageKey = "转写中断，请检查中文语音资源。已识别的文字会保留。"
        }
        onTransition?()
    }

    /// Separate action. Installing assets never starts recording.
    func installModel() {
        guard phase == .ready else { return }
        clearMessage()
        set(.downloading)
        let current = ticket
        work = Task {
            do {
                let (module, _) = try await Self.module()
                if let installation = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
                    try await installation.downloadAndInstall()
                }
                guard current == ticket else { return }
                messageKey = "中文语音资源已就绪，点麦克风开始。"
            } catch {
                guard current == ticket else { return }
                messageKey = "中文语音资源暂不可用，可稍后重试。"
                remedy = .model
            }
            set(.ready)
        }
    }

    #if DEBUG
    /// Exercise the exact microphone conversion and speech stream with a
    /// synthetic input file, without ever requesting access to a microphone.
    static func replay(_ url: URL) async throws -> String {
        let (module, locale) = try await module()
        guard await SpeechTranscriber.installedLocales.contains(locale) else { throw VoiceIssue.model }
        let pipeline = Transcription(module: module)
        try await stream(url, into: pipeline) { _ in }
        return try await pipeline.finish()
    }

    private static func stream(_ url: URL, into pipeline: Transcription,
                               partial: @escaping @MainActor (String) -> Void) async throws {
        let input = try AVAudioFile(forReading: url)
        let feed = try await pipeline.start(format: input.processingFormat, partial: partial, meter: { _ in }, failure: {})
        while input.framePosition < input.length {
            let buffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: 2048)!
            try input.read(into: buffer)
            guard buffer.frameLength > 0 else { break }
            feed.push(buffer)
        }
    }
    #endif
}
