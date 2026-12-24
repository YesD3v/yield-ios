// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import MediaPlayer
import UIKit

/// What the lock screen, the Dynamic Island and a headphone's buttons know about, and what they can do.
@MainActor let lockScreen = LockScreen()
@MainActor final class LockScreen {
    private var picture: (of: String, image: UIImage)?
    private var asked = ""
    private var waiting = false
    private var isOpen = false

    func open() {
        if isOpen { return }
        isOpen = true
        let c = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ act: @escaping @MainActor (MPRemoteCommandEvent) -> Void) {
            command.isEnabled = true
            command.addTarget { e in DispatchQueue.main.async { MainActor.assumeIsolated { act(e) } }; return .success }
        }
        on(c.playCommand) { _ in deck.resume() }
        on(c.pauseCommand) { _ in deck.pause() }
        on(c.togglePlayPauseCommand) { _ in deck.toggle() }
        on(c.nextTrackCommand) { _ in deck.skip(byHand: true) }
        on(c.previousTrackCommand) { _ in deck.previous() }
        on(c.changePlaybackPositionCommand) { e in if let e = e as? MPChangePlaybackPositionCommandEvent { deck.seek(e.positionTime) } }
        on(c.changeShuffleModeCommand) { _ in deck.toggleShuffle() }
        on(c.changeRepeatModeCommand) { e in if let e = e as? MPChangeRepeatModeCommandEvent { deck.set(repeat: e.repeatType == .one ? .one : e.repeatType == .all ? .all : .off) } }
        c.likeCommand.localizedTitle = t("Add to Liked Songs")
        on(c.likeCommand) { _ in if let s = deck.current { app.toggleLike(s) } }
    }

    /// Several changes at once are shown once.
    func refresh() {
        if waiting { return }
        waiting = true
        Task { waiting = false; show(); outside.show() }
    }

    private func show() {
        let center = MPNowPlayingInfoCenter.default()
        guard let s = deck.current else { center.nowPlayingInfo = nil; return }
        open()
        let speed = deck.soundNow.speed
        var i: [String: Any] = [MPMediaItemPropertyTitle: s.title, MPMediaItemPropertyArtist: s.artist, MPNowPlayingInfoPropertyElapsedPlaybackTime: deck.position, MPNowPlayingInfoPropertyPlaybackRate: deck.playing ? speed : 0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: speed, MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue]
        if !s.album.isEmpty, s.album != "YouTube" { i[MPMediaItemPropertyAlbumTitle] = s.album }
        if deck.length > 0 { i[MPMediaItemPropertyPlaybackDuration] = deck.length }
        let url = app.coverOf(s)
        if let url, let p = picture, p.of == url { i[MPMediaItemPropertyArtwork] = LockScreen.artwork(p.image) }
        center.nowPlayingInfo = i
        let c = MPRemoteCommandCenter.shared()
        c.likeCommand.isActive = app.isLiked(s)
        c.changeShuffleModeCommand.currentShuffleType = deck.shuffle ? .items : .off
        c.changeRepeatModeCommand.currentRepeatType = deck.repeats == .one ? .one : deck.repeats == .all ? .all : .off
        if let url, picture?.of != url, asked != url {
            asked = url
            Task { if let m = await Pictures.shared.get(url, 1080) { picture = (url, m); refresh() }; if asked == url { asked = "" } }
        }
    }
    // (Asked for on a thread of the phone's own.)
    nonisolated private static func artwork(_ m: UIImage) -> MPMediaItemArtwork { MPMediaItemArtwork(boundsSize: m.size) { _ in m } }
}
