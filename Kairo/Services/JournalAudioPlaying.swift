//
//  JournalAudioPlaying.swift
//  Kairo
//
//  Created by Andrii Kovner on 26.12.26.
//

import Foundation
import AVFoundation

// MARK: - Audio Player Interface

@MainActor
protocol JournalAudioPlaying: AnyObject {

    var duration: TimeInterval { get }

    var currentTime: TimeInterval { get set }

    var isPlaying: Bool { get }

    var delegate: (any AVAudioPlayerDelegate)? { get set }

    var numberOfLoops: Int { get set }

    func prepareToPlay() -> Bool

    func play() -> Bool

    func pause()

    func stop()
}

// MARK: - AVAudioPlayer Conformance

extension AVAudioPlayer: JournalAudioPlaying {}
