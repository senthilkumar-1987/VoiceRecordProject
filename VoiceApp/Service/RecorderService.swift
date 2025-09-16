//
//  RecorderService.swift
//  VoiceApp
//
//  Created by SenthilKumar on 14/09/25.
//

import Foundation
import Combine
import AVFoundation
import UIKit
final class RecorderService: ObservableObject {
    static let shared = RecorderService()
    enum State: String {
    case idle, recording, paused
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var isRecording: Bool = false
    @Published private(set) var currentSegmentURL: URL? = nil
    private let engine = AVAudioEngine()
    private var inputFormat: AVAudioFormat!
    private var segmentFiles: [URL] = []
    private var session = AVAudioSession.sharedInstance()
    private var audioFolder: URL
    private var timerCancellable: AnyCancellable?
    
    // MARK: - Interruption / Route / Media service handling (Add into RecorderService)

    private var wasRecordingBeforeInterruption: Bool = false
    private var userRequestedPause: Bool = false // set true when user intentionally pauses
    private var wasRecordingBeforeBackground = false

    init() {
    // folder to write temporary segment files
    let fm = FileManager.default
    let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
    audioFolder = docs.appendingPathComponent("Recordings", isDirectory: true)
    try? fm.createDirectory(at: audioFolder, withIntermediateDirectories: true, attributes: nil)

        setupNotifications()
    }
    deinit {
    NotificationCenter.default.removeObserver(self)
    engine.stop()
    }
    // MARK: - Public API

    func startRecording() throws {
    guard state == .idle else { return }
    try configureAudioSession()
    try startEngineAndTap()
    state = .recording
    isRecording = true
    }

    func pauseRecording() {
    guard state == .recording else { return }
    // stop tap & engine but don't finalize — segment is closed and kept
    userRequestedPause = true
    stopEngineAndTap()
    state = .paused
    //isRecording = false
    }

    func resumeRecording() throws {
        guard state == .paused else { return }
        userRequestedPause = false
        try configureAudioSession()
        try startEngineAndTap()
        state = .recording
//        if wasRecordingBeforeInterruption {
//            print("resumeRecording wasRecordingBeforeInterruption")
//            isRecording = false
//        }
//        else {
//            print("not wasRecordingBeforeInterruption")
//            isRecording = true
//        }
    
    }
    func stopRecording(completion: @escaping (Result<URL, Error>) -> Void) {
    // stop engine if running
    userRequestedPause = false
    wasRecordingBeforeInterruption = false
    stopEngineAndTap()
    state = .idle
    isRecording = false

    // merge segments into final file
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
    guard let self = self else { return }
    do {
        mergeSegments { result in
            switch result {
            case .success(let url):
                print("Merged file at \(url)")
                completion(.success(url))
            case .failure(let error):
                print("Merge failed: \(error)")
            }
        }
        
   
    } catch {
    DispatchQueue.main.async {
    completion(.failure(error))
    }
    }

    // cleanup segments
    self.cleanupSegments()
    }
    }
    // MARK: - Engine + File handling

    private func startEngineAndTap() throws {
    // Ensure session active
    try session.setActive(true)

    let input = engine.inputNode
    inputFormat = input.inputFormat(forBus: 0)

    // create new segment file
    let segURL = audioFolder.appendingPathComponent(UUID().uuidString).appendingPathExtension("caf")
    currentSegmentURL = segURL
    segmentFiles.append(segURL)

    let file = try AVAudioFile(forWriting: segURL, settings: inputFormat.settings)

    input.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { buffer, when in
    do {
    try file.write(from: buffer)
    } catch {
    print("Failed to write buffer to file: \(error)")
    }
    }

    if !engine.isRunning {
    try engine.start()
    }
    }
    
    private func stopEngineAndTap() {
    let input = engine.inputNode
    input.removeTap(onBus: 0)
    if engine.isRunning {
    engine.pause()
    }
    currentSegmentURL = nil
    // do not deactivate AVAudioSession here; keep active so background recording continuity works when resuming quickly
    }// Merge using AVAssetExportSession (non-destructive concatenation)
    private func mergeSegments(completion: @escaping (Result<URL, Error>) -> Void) {
        guard !segmentFiles.isEmpty else {
            completion(.failure(NSError(domain: "RecorderService",
                                        code: -1,
                                        userInfo: [NSLocalizedDescriptionKey: "No segments recorded"])))
            return
        }

        let composition = AVMutableComposition()
        guard let compositionTrack = composition.addMutableTrack(withMediaType: .audio,
                                                                 preferredTrackID: kCMPersistentTrackID_Invalid) else {
            completion(.failure(NSError(domain: "RecorderService",
                                        code: -2,
                                        userInfo: [NSLocalizedDescriptionKey: "Failed to create track"])))
            return
        }

        var insertTime = CMTime.zero
        for url in segmentFiles {
            let asset = AVURLAsset(url: url)
            if let track = asset.tracks(withMediaType: .audio).first {
                let timeRange = CMTimeRange(start: .zero, duration: asset.duration)
                do {
                    try compositionTrack.insertTimeRange(timeRange, of: track, at: insertTime)
                    insertTime = CMTimeAdd(insertTime, asset.duration)
                } catch {
                    completion(.failure(error))
                    return
                }
            }
        }

        // Export final merged file
        let finalURL = audioFolder.appendingPathComponent("Recording_\(ISO8601DateFormatter().string(from: Date())).m4a")
        try? FileManager.default.removeItem(at: finalURL)

        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetAppleM4A) else {
            completion(.failure(NSError(domain: "RecorderService",
                                        code: -2,
                                        userInfo: [NSLocalizedDescriptionKey: "Could not create exporter"])))
            return
        }

        exporter.outputFileType = .m4a
        exporter.outputURL = finalURL

        exporter.exportAsynchronously {
            switch exporter.status {
            case .completed:
                completion(.success(finalURL))
            case .failed, .cancelled:
                completion(.failure(exporter.error ?? NSError(domain: "RecorderService",
                                                             code: -3,
                                                             userInfo: [NSLocalizedDescriptionKey: "Export failed"])))
            default:
                break
            }
        }
    }
    private func cleanupSegments() {
    for url in segmentFiles {
    try? FileManager.default.removeItem(at: url)
    }
    segmentFiles.removeAll()
    }

    // MARK: - Audio session & interruptions

    private func configureAudioSession() throws {
    try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
    try session.setActive(true)
    }

    private func setupNotifications() {
    NotificationCenter.default.addObserver(self, selector: #selector(handleInterruption(_:)), name: AVAudioSession.interruptionNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(handleRouteChange(_:)), name: AVAudioSession.routeChangeNotification, object: nil)
    // Observe app lifecycle to ensure session remains active in background
    NotificationCenter.default.addObserver(self, selector: #selector(appDidEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        
        NotificationCenter.default.addObserver(self,
                                                   selector: #selector(mediaServicesWereLost(_:)),
                                                   name: AVAudioSession.mediaServicesWereLostNotification,
                                                   object: nil)

            NotificationCenter.default.addObserver(self,
                                                   selector: #selector(mediaServicesWereReset(_:)),
                                                   name: AVAudioSession.mediaServicesWereResetNotification,
                                                   object: nil)

            NotificationCenter.default.addObserver(self,
                                                   selector: #selector(appDidEnterBackground),
                                                   name: UIApplication.didEnterBackgroundNotification,
                                                   object: nil)
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appWillEnterForeground),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )
    }

    @objc private func appDidEnterBackground() {
    // iOS allows background audio recording if app has Background Modes -> Audio checked
    // Keep session active. Nothing else needed here.
        
        if isRecording == true {
            wasRecordingBeforeBackground = true

        }
    }
    @objc private func appWillEnterForeground() {
        if wasRecordingBeforeBackground {
            wasRecordingBeforeBackground = false
            do {
                try self.resumeRecording()
            } catch {
                print("Failed to resume after interruption: \(error)")
            }
        }else {
            isRecording = true
            do {
                try self.resumeRecording()
            } catch {
                print("Failed to resume after interruption: \(error)")
            }
        }
    }
    // Media services lost/reset (rare but must be handled)
    // If media services are lost, AVAudioEngine must be rebuilt.
    @objc private func mediaServicesWereLost(_ n: Notification) {
        // system audio services were lost — stop engine and mark state
        print("Media services lost; stopping engine.")
        engine.stop()
        // don't change segment files - they'll be merged later
    }
    @objc private func mediaServicesWereReset(_ n: Notification) {
        // Recreate audio engine/taps — we must re-install tap if we were recording before reset
        print("Media services reset; rebuilding audio engine.")
        rebuildEngineAfterMediaReset()
    }
    private func rebuildEngineAfterMediaReset() {
        // Reinitialize engine and, if we were recording (state == .recording), restart the tap
        // Keep booleans consistent: but be conservative — only auto-restart if we were actively recording and user didn't pause.
        engine.reset()
        // Recreate nodes if you had custom nodes. For a simple input tap, re-use engine.inputNode.
        if state == .recording && !userRequestedPause {
            do {
                try configureAudioSession()
                try startEngineAndTap()
            } catch {
                print("Failed to restart engine after media services reset: \(error)")
                // Put service into paused/idle state to avoid accidental behavior
                state = .paused
                isRecording = false
            }
        }
    }
    @objc private func handleInterruption(_ notification: Notification) {
            guard let userInfo = notification.userInfo,
                  let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
            
            switch type {
            case .began:
                print("🎤 Mic taken by another app or system")
                if  isRecording == true {

                    wasRecordingBeforeInterruption = true
                    isRecording = true
                    pauseRecording()
                }
                
            case .ended:
                print("🎤 Mic available again")
                if let optionValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt {
                    let options = AVAudioSession.InterruptionOptions(rawValue: optionValue)
                    if options.contains(.shouldResume), wasRecordingBeforeInterruption {
                        //recorder?.record()
                        wasRecordingBeforeInterruption = false
                        
                        do {
                            try self.resumeRecording()
                        } catch {
                            print("Failed to resume after interruption: \(error)")
                        }
                        print("▶️ Resumed after call ended")
                    }
                }
                
            default: break
            }
        }
        

    @objc private func handleRouteChange(_ n: Notification) {
    guard let info = n.userInfo,
    let reasonValue = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
    let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else { return }

    switch reason {
    case .oldDeviceUnavailable:
    // e.g. headset unplugged — you may want to continue recording from mic, no action required
    break
    default:
    break
    }
    }
}



