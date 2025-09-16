//
//  RecordingViewModel.swift
//  VoiceApp
//
//  Created by SenthilKumar on 15/09/25.
//

import Foundation
import Foundation
import Combine
import UIKit
final class RecordingViewModel: ObservableObject {
@Published var isRecording = false
@Published var isPaused = false
@Published var recordedFileURL: URL? = nil
@Published var errorMessage: String? = nil
private let recorder = RecorderService()
private var cancellables: Set<AnyCancellable> = []
private let record = RecorderService.shared
    private var wasRecordingBeforeBackground = false

init() {
    recorder.$isRecording
        .assign(to: \.isRecording, on: self)
        .store(in: &cancellables)
    recorder.$state.sink { [weak self] state in
    self?.isPaused = (state == .paused)
    }.store(in: &cancellables)
}
    func toggleRecording() {
        if !isRecording {
            // Start new recording
            
            start()
            isRecording = true
            isPaused = false
        } else {
            if isPaused {
                
                // Resume
                resume()
                isPaused = false
                isRecording = true
            } else {
                
                // Pause
                pause()
                isPaused = true
                isRecording = true
            }
        }
    }
func start() {
    do {
    try recorder.startRecording()
    } catch {
    errorMessage = "Failed to start: \(error.localizedDescription)"
    }
}

func pause() {
    
    recorder.pauseRecording()
}

func resume() {
    do {
    try recorder.resumeRecording()
        
    } catch {
    errorMessage = "Failed to resume: \(error.localizedDescription)"
}
}

func stop() {
    recorder.stopRecording { [weak self] result in
    switch result {
    case .success(let url):
    DispatchQueue.main.async {
    self?.recordedFileURL = url
    self?.isRecording = false
    self?.isPaused = false
        NotificationCenter.default.post(name: .recordingFinished, object: nil)
}
case .failure(let err):
    DispatchQueue.main.async {
    self?.errorMessage = "Failed to finalize recording: \(err.localizedDescription)"
           }
         }
    }
}
}
extension Notification.Name {
    static let recordingFinished = Notification.Name("recordingFinished")
}
