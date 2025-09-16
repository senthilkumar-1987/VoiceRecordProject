//
//  RecordedListViewModel.swift
//  VoiceApp
//
//  Created by SenthilKumar on 15/09/25.
//

import Foundation
class RecordedListViewModel: ObservableObject {
    @Published var recordings: [Recording] = []
    private let audioFolder: URL
    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.audioFolder = docs.appendingPathComponent("Recordings")
        loadRecordings()
    }
    func loadRecordings() {
        do {
            if !FileManager.default.fileExists(atPath: audioFolder.path) {
                try FileManager.default.createDirectory(at: audioFolder, withIntermediateDirectories: true)
            }
            
            let files = try FileManager.default.contentsOfDirectory(at: audioFolder,
                                                                    includingPropertiesForKeys: nil,
                                                                    options: .skipsHiddenFiles)
            self.recordings = files
                .filter { $0.pathExtension == "m4a" }
                .map { Recording(fileURL: $0) }
                .sorted { $0.fileURL.lastPathComponent > $1.fileURL.lastPathComponent }
            
        } catch {
            print("Error loading recordings: \(error)")
        }
    }
    
    func delete(_ recording: Recording) {
        do {
            try FileManager.default.removeItem(at: recording.fileURL)
            loadRecordings()
        } catch {
            print("Failed to delete: \(error)")
        }
    }
}
