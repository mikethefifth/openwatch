import AVFoundation
import Foundation
@preconcurrency import Speech

/// Audio half of the CarPlay voice experience: speech-to-text for the prompt
/// and text-to-speech for the reply. It uses whatever audio route iOS has
/// chosen — in a car that is the vehicle's microphone and speakers.
@MainActor
final class CarPlayVoiceEngine: NSObject {
  enum ListenError: LocalizedError {
    case speechNotAuthorized
    case microphoneNotAuthorized
    case unavailable
    case noSpeech

    var errorDescription: String? {
      switch self {
      case .speechNotAuthorized: "Speech recognition isn’t allowed. Enable it for OpenWatch in Settings."
      case .microphoneNotAuthorized: "Microphone access isn’t allowed. Enable it for OpenWatch in Settings."
      case .unavailable: "Speech recognition isn’t available right now."
      case .noSpeech: "I didn’t catch that."
      }
    }
  }

  private let synthesizer = AVSpeechSynthesizer()
  private let recognizer: SFSpeechRecognizer? = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))

  private var audioEngine: AVAudioEngine?
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var task: SFSpeechRecognitionTask?
  private var latestTranscript = ""
  private var listenContinuation: CheckedContinuation<String, Error>?
  private var hasFinishedListening = false
  private var silenceTask: Task<Void, Never>?

  private var speechCompletion: (() -> Void)?
  private var isStoppingSpeech = false

  override init() {
    super.init()
    synthesizer.delegate = self
  }

  // MARK: Speaking

  /// Speaks `text` and calls `completion` on the main actor when the voice has
  /// finished (or immediately when the text is empty).
  func speak(_ text: String, completion: @escaping () -> Void) {
    cancelListening()
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      completion()
      return
    }
    configureSession()
    if synthesizer.isSpeaking {
      isStoppingSpeech = true
      synthesizer.stopSpeaking(at: .immediate)
    }
    speechCompletion = completion
    let utterance = AVSpeechUtterance(string: trimmed)
    utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
    utterance.rate = AVSpeechUtteranceDefaultSpeechRate
    synthesizer.speak(utterance)
  }

  func stopSpeaking() {
    guard synthesizer.isSpeaking else { return }
    isStoppingSpeech = true
    synthesizer.stopSpeaking(at: .immediate)
    // Resume whoever awaited speak(); the didCancel callback that follows is
    // the one we just requested and is ignored.
    finishSpeech()
  }

  private func finishSpeech() {
    guard let completion = speechCompletion else { return }
    speechCompletion = nil
    completion()
  }

  // MARK: Listening

  /// Records one utterance and resolves with its transcript. Silence for
  /// about 1.6 s after speech ends the turn, as does the 20 s ceiling.
  func listen() async throws -> String {
    stopSpeaking()
    cancelListening()

    let speechStatus = await withCheckedContinuation { (continuation: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
      SFSpeechRecognizer.requestAuthorization { status in
        continuation.resume(returning: status)
      }
    }
    guard speechStatus == .authorized else { throw ListenError.speechNotAuthorized }
    let microphoneGranted = await AVAudioApplication.requestRecordPermission()
    guard microphoneGranted else { throw ListenError.microphoneNotAuthorized }
    guard let recognizer, recognizer.isAvailable else { throw ListenError.unavailable }

    configureSession()
    let engine = AVAudioEngine()
    let request = SFSpeechAudioBufferRecognitionRequest()
    request.shouldReportPartialResults = true
    let input = engine.inputNode
    let format = input.outputFormat(forBus: 0)
    input.removeTap(onBus: 0)
    input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak request] buffer, _ in
      request?.append(buffer)
    }
    engine.prepare()
    do {
      try engine.start()
    } catch {
      input.removeTap(onBus: 0)
      throw ListenError.unavailable
    }

    audioEngine = engine
    self.request = request
    latestTranscript = ""
    hasFinishedListening = false

    return try await withCheckedThrowingContinuation { continuation in
      listenContinuation = continuation
      task = recognizer.recognitionTask(with: request) { [weak self] result, error in
        let transcript = result?.bestTranscription.formattedString ?? ""
        let isFinal = result?.isFinal ?? false
        let failed = error != nil
        Task { @MainActor [weak self] in
          self?.handleRecognition(transcript: transcript, isFinal: isFinal, failed: failed)
        }
      }
      silenceTask?.cancel()
      silenceTask = Task { @MainActor [weak self] in
        try? await Task.sleep(for: .seconds(20))
        guard !Task.isCancelled else { return }
        self?.finishListening()
      }
    }
  }

  private func handleRecognition(transcript: String, isFinal: Bool, failed: Bool) {
    guard listenContinuation != nil, !hasFinishedListening else { return }
    if !transcript.isEmpty {
      latestTranscript = transcript
      scheduleSilenceCheck()
    }
    if isFinal {
      finishListening()
    } else if failed {
      finishListening(error: latestTranscript.isEmpty ? ListenError.noSpeech : nil)
    }
  }

  private func scheduleSilenceCheck() {
    silenceTask?.cancel()
    silenceTask = Task { @MainActor [weak self] in
      try? await Task.sleep(for: .seconds(1.6))
      guard !Task.isCancelled else { return }
      self?.finishListening()
    }
  }

  private func finishListening(error: Error? = nil) {
    guard !hasFinishedListening, let continuation = listenContinuation else { return }
    hasFinishedListening = true
    listenContinuation = nil
    silenceTask?.cancel()
    silenceTask = nil
    stopAudio()
    let transcript = latestTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
    if let error {
      continuation.resume(throwing: error)
    } else if transcript.isEmpty {
      continuation.resume(throwing: ListenError.noSpeech)
    } else {
      continuation.resume(returning: transcript)
    }
  }

  /// Stops the microphone without delivering a transcript (the pending
  /// `listen()` throws `CancellationError`).
  func cancelListening() {
    silenceTask?.cancel()
    silenceTask = nil
    guard let continuation = listenContinuation else {
      stopAudio()
      return
    }
    hasFinishedListening = true
    listenContinuation = nil
    stopAudio()
    continuation.resume(throwing: CancellationError())
  }

  func shutdown() {
    stopSpeaking()
    cancelListening()
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }

  // MARK: Plumbing

  private func configureSession() {
    let session = AVAudioSession.sharedInstance()
    try? session.setCategory(.playAndRecord, mode: .default, options: [.duckOthers])
    try? session.setActive(true)
  }

  private func stopAudio() {
    if let engine = audioEngine {
      engine.stop()
      engine.inputNode.removeTap(onBus: 0)
    }
    request?.endAudio()
    task?.cancel()
    audioEngine = nil
    request = nil
    task = nil
  }
}

extension CarPlayVoiceEngine: AVSpeechSynthesizerDelegate {
  nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
    Task { @MainActor in self.finishSpeech() }
  }

  nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
    Task { @MainActor in
      if self.isStoppingSpeech {
        self.isStoppingSpeech = false
        return
      }
      self.finishSpeech()
    }
  }
}
