//
//  ContentView.swift
//  VoiceApp
//
//  Created by SenthilKumar on 14/09/25.
//

import SwiftUI
import CoreData
import AVFoundation
import AVKit
struct ContentView: View {
    
    @StateObject private var viewModel = RecordedListViewModel()
    @StateObject private var vm = RecordingViewModel()
    @State private var player: AVAudioPlayer?
    @State private var currentlyPlayingURL: URL?
    var body: some View {
        
        VStack {
            Text(vm.isRecording ? (vm.isPaused ? "Paused" : "Recording…") : "Idle")
                .font(.title)
            
            Button(action: {
                vm.toggleRecording()
            }) {
                Label(
                    vm.isRecording ? (vm.isPaused ? "Resume" : "Pause") : "Record",
                    systemImage: vm.isRecording ? (vm.isPaused ? "play.fill" : "pause.fill") : "circle.fill"
                )
                .font(.title)
            }
            .padding()
            
            if vm.isRecording {
                Button(action: {
                    vm.stop()
                }) {
                    Label("Stop", systemImage: "stop.fill")
                        .font(.title)
                }
                .padding()
            }
                    
        }
        .padding()
        .navigationTitle("Recordings")
        .frame(maxWidth: .infinity, minHeight: 200)   // expand full screen width
        .background(Color.secondary.opacity(0.2))
        .cornerRadius(10)
        .shadow(color: .white.opacity(0.3), radius: 10, x: 0, y: 0)
        
        //List
        List {
        
                ForEach(viewModel.recordings) { recording in
                    HStack {
                        Text(recording.fileURL.lastPathComponent)
                            .lineLimit(1)
                        Spacer()
                        Button {
                            togglePlay(for: recording.fileURL)
                        } label: {
                            Image(systemName: currentlyPlayingURL == recording.fileURL ? "stop.circle.fill" : "play.circle.fill")
                                .font(.title2)
                        }
                        
                    }
                    .padding()
                    .frame(maxWidth: .infinity)   // expand full screen width
                    .background(Color.green.opacity(0.2))
                    .cornerRadius(10)
                    //.shadow(color: .white.opacity(0.3), radius: 10, x: 0, y: 0)
                }
                .onDelete { indexSet in
                    indexSet.map { viewModel.recordings[$0] }.forEach(viewModel.delete)
                }
            
        }
        
        .onAppear() {
            viewModel.loadRecordings()
        }
        .onReceive(NotificationCenter.default.publisher(for: .recordingFinished)) { _ in
                    viewModel.loadRecordings()
                }
    }
    private func togglePlay(for url: URL) {
            if currentlyPlayingURL == url {
                // stop playback
                player?.stop()
                currentlyPlayingURL = nil
            } else {
                do {
                    player = try AVAudioPlayer(contentsOf: url)
                    player?.delegate = AVPlayerDelegateHelper {
                        self.currentlyPlayingURL = nil
                    }
                    player?.prepareToPlay()
                    player?.play()
                    currentlyPlayingURL = url
                } catch {
                    print("Playback error: \(error)")
                }
            }
        }
    private func play(url: URL) {
    do {
    player = try AVAudioPlayer(contentsOf: url)
    player?.prepareToPlay()
    player?.play()
    } catch {
    print("Play error: \(error)")
    }
    }
}
class AVPlayerDelegateHelper: NSObject, AVAudioPlayerDelegate {
    private let onFinish: () -> Void
    init(onFinish: @escaping () -> Void) {
        self.onFinish = onFinish
    }
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        onFinish()
    }
}
#Preview {
    ContentView()
}
