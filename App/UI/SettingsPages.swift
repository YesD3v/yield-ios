// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

private struct Part: Identifiable { let id: String, name: String, about: String, icon: String, group: Int }
private let PARTS: [Part] = ([
    ("playback", "Playback", "How songs sound and how fast they go.", "play.circle", 0), ("equalizer", "Equalizer", "Shape the sound, or pick a curve that's ready.", "slider.vertical.3", 0), ("lyrics", "Lyrics", "How lyrics look, and in which language.", "quote.bubble", 0),
    ("appearance", "Appearance", "Choose the overall appearance of the app.", "paintpalette", 1), ("covers", "Covers", "How mixes, playlists and genres are drawn.", "photo.stack", 1),
    ("taste", "Recommendations", "How Yield picks music for you: Home, Explore, mixes, radio and what plays next.", "sparkles", 2), ("local", "Your files", "Play music you already have on this phone.", "folder", 2),
    ("import", "Import", "Bring in a playlist, album or song: copy its share link in another app and paste it here.", "link", 2),
    ("storage", "Storage", "What Yield keeps on this phone.", "internaldrive", 3), ("carry", "Your data", "Take your library, history and settings to another device, or keep them in a file.", "arrow.left.arrow.right", 3),
    ("sync", "Device Sync", "Keep your devices alike, and control one from the other.", "laptopcomputer.and.iphone", 3),
    ("connection", "Connection", "How Yield reaches YouTube and everybody else.", "globe", 3), ("about", "About", "Your version, updates, and what Yield is made of.", "info.circle", 3),
] as [(String, String, String, String, Int)]).map { Part(id: $0.0, name: $0.1, about: $0.2, icon: $0.3, group: $0.4) }
private let GROUPS = ["Player", "Interface", "Music", "Application"]

/// What the search finds: the page, the setting, other words for it.
private let FINDS: [(String, String, String)] = [
    ("you", "Your listening", "stats top artists songs hours played wrapped styles favorite album"), ("playback", "Speed", "faster slower tempo"), ("playback", "Slowed, nightcore", "reverb style edit sped up"), ("playback", "Pitch", "higher lower semitones key follows speed record"),
    ("playback", "Reverb", "room hall echo space"), ("playback", "Just for this song", "own speed equalizer remember per song"), ("playback", "Same loudness for every song", "normalize volume level quiet loud lufs replaygain"), ("playback", "Pause when headphones are unplugged", "disconnect resume bluetooth"),
    ("playback", "8D audio", "spatial surround headphones orbit circle"), ("playback", "Music quality", "opus aac data saver bitrate kbps"), ("playback", "Tap on a song", "click play next queue"), ("equalizer", "Equalizer", "eq bass treble bands presets boost"),
    ("equalizer", "Save a curve", "own preset custom equalizer"), ("lyrics", "Lyrics timing", "sync offset delay early late sooner later nudge"), ("lyrics", "Lyrics source", "source netease lrclib youtube music wrong switch"), ("lyrics", "Translate lyrics", "language google"),
    ("lyrics", "Text size", "bigger smaller lyrics font blur distance"), ("appearance", "Halftone", "look design flat dots"), ("appearance", "Liquid glass", "look design blur transparent"), ("appearance", "Color theme", "accent colour own new dynamic"),
    ("appearance", "Dark or light", "mode night day white black"), ("appearance", "Background", "tint brightness motion blur"), ("appearance", "Visualizer on Home", "waves bars dots"), ("appearance", "Playing indicator", "waveform bars speaker mark"),
    ("appearance", "Language", "english deutsch français español italiano português русский translate"), ("appearance", "Cover in the player", "size bigger smaller"), ("covers", "Covers", "dotted dynamic color name mix playlists genres own picture"), ("covers", "Logo of the service on covers", "corner icon badge where it came from"),
    ("taste", "Familiar or new", "discover fresh known"), ("taste", "Hits or deep cuts", "popular famous"), ("taste", "Types of music", "genre style more less never"), ("taste", "Not interested", "block hide artist song dislike"), ("taste", "New music", "release follow artists bell"),
    ("taste", "Explicit songs", "swearing clean"), ("taste", "AI music", "artificial intelligence generated suno udio label tag gray hide filter block"), ("taste", "Smart shuffle", "mix in similar"), ("taste", "Keep playing", "autoplay queue radio endless"), ("taste", "Charts", "country explore"), ("taste", "Sections on Home", "rows hide sections new picks"), ("local", "Your files", "mp3 flac own music phone device"),
    ("import", "Import", "spotify apple youtube soundcloud deezer amazon link playlist transfer"), ("import", "Verify songs after an import", "wrong missing"), ("import", "From another Yield", "library transfer move desktop android backup"), ("storage", "Offline mode", "no internet flight"), ("storage", "Downloads", "offline remove lyrics"),
    ("playback", "Lossless", "flac wav alac hi-res hifi quality bit perfect own files"), ("sync", "Device Sync", "library remote control appearance synchronize phone pc devices automatic"), ("taste", "Skipped too often", "skip habits dislike another chance"), ("appearance", "Play button", "circle round plain pause"), ("appearance", "Buttons in the player", "bar lyrics queue sleep timer speakers airplay full screen order move hide"), ("carry", "Send everything to another device", "move transfer sync phone pc computer wifi airdrop localsend new device share data library"), ("carry", "Everything as a file", "export import backup restore json data library history playlists liked songs save"),
    ("connection", "Proxy", "socks5 http network internet youtube blocked country through address port password"), ("connection", "With a VPN", "warp cloudflare one split tunneling sign in network blocked"), ("storage", "Song cache", "disk space limit clear"), ("about", "Updates", "update newer version check"), ("about", "Stats for nerds", "codec bitrate info"), ("about", "License", "third party notices website version"),
]

@MainActor private func open(_ p: String) { app.go(.setting(p), name: t(PARTS.first { $0.id == p }?.name ?? "You")) }
/// Changes how songs are picked, and picks anew.
@MainActor private func taste(_ f: (inout Taste) -> Void) { app.change { f(&$0.taste) }; app.tasteChanged() }

struct SettingsPage: View {
    let page: String
    @State private var find = ""
    @Environment(\.look) private var p

    var body: some View {
        let part = PARTS.first { $0.id == page }, title = t(part?.name ?? ["": "Settings", "you": "You", "license": "License", "notices": "Third-party notices", "log": "The log"][page] ?? "Settings")
        let all = ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let part { Text(t(part.about)).font(type(14)).lineSpacing(2).foregroundStyle(p.subtle).padding(.horizontal, SIDE).padding(.bottom, 2) }
                switch page {
                case "": main
                case "you": YouPage()
                case "playback": JustThis(); SoundRows(); Playback()
                case "equalizer": JustThis(); EqualizerBoard()
                case "lyrics": LyricsRows()
                case "appearance": AppearancePage()
                case "covers": CoversPage()
                case "taste": TastePage()
                case "local": LocalPage()
                case "import": ImportPage()
                case "storage": StoragePage()
                case "carry": CarryPage()
                case "sync": SyncPage()
                case "connection": ConnectionPage()
                case "about": AboutPage()
                default: Legal(page: page)
                }
            }
            .padding(.bottom, 30)
        }
        .scrollDismissesKeyboard(.interactively).onBackdrop().navigationTitle(title).toolbarTitleDisplayMode(.large)
        if page.isEmpty { all.searchable(text: $find, placement: .navigationBarDrawer(displayMode: .always), prompt: Text(t("Find a setting"))) } else { all }
    }

    @ViewBuilder private var main: some View {
        if !find.isBlank {
            let words = find.lowercased().words, hits = FINDS.filter { f in let all = "\(f.1) \(t(f.1)) \(f.2)".lowercased(); return words.allSatisfy { all.contains($0) } }
            if hits.isEmpty { Nothing("magnifyingglass", t("Nothing found")) } else { Board { ForEach(hits, id: \.1) { h in DoRow(PARTS.first { $0.id == h.0 }?.icon ?? "person", h.1, t(PARTS.first { $0.id == h.0 }?.name ?? "You")) { open(h.0) } } } }
        } else {
            Board { DoRow("person.crop.circle", "You", t("Your top artists, songs and styles")) { open("you") } }
            ForEach(Array(GROUPS.enumerated()), id: \.offset) { g, name in Board(name) { ForEach(PARTS.filter { $0.group == g }) { x in DoRow(x.icon, x.name, t(x.about)) { open(x.id) } } } }
        }
    }
}

// MARK: - playback

struct JustThis: View {
    var body: some View {
        let s = deck.current, own = deck.ownSound != nil
        Board { SwitchRow("music.note", "Just for this song", s.map { tf(own ? "What you change here stays with “{0}”" : "Give “{0}” a speed, pitch, effects and equalizer of its own", $0.title) } ?? "Play a song first", own) { deck.own(sound: $0) }.only(s != nil) }
    }
}

/// Speed, pitch and effects: in Settings, and in the player's sheet.
struct SoundRows: View {
    var body: some View {
        let s = deck.soundNow
        Board("Speed and effects") {
            VStack(spacing: 0) {
                SetRow("opticaldisc", t("Style"), t("The usual edits, in one tap"))
                Lines { ForEach(Sound.STYLES, id: \.0) { k, n in Chip(t(n), on: s.style == k) { withAnimation(.smooth(duration: 0.3)) { deck.change { $0 = $0.styled(k) } } } } }.padding(.horizontal, 14).padding(.bottom, 14)
            }
            SlideRow("gauge.with.needle", "Speed", s.pitchFollows ? "The pitch goes along with it" : "The pitch stays as it is", s.speed, 0.5...2, 0.05) { "\(Presets.num(Float(($0 * 100).rounded() / 100)))×" } set: { v in deck.change { $0.speed = v } }
            SwitchRow("link", "Pitch follows the speed", "Like a record: slower is deeper, faster is higher", s.pitchFollows) { v in deck.change { $0.pitchFollows = v } }
            SlideRow("arrow.up.and.down", "Pitch", "In semitones. The speed stays as it is", s.semitones, -12...12, 1) { $0 == 0 ? "0" : String(format: "%+.0f", $0) } set: { v in deck.change { $0.semitones = v } }
            SlideRow("dot.radiowaves.right", "Reverb", "How much of a room is around the music", s.reverb, 0...100, 1) { $0 == 0 ? t("Off") : "\(Int($0))%" } set: { v in deck.change { $0.reverb = v } }
            ChoiceRow("square.split.bottomrightquarter", "Room size", "", s.room, Sound.ROOMS) { v in deck.change { $0.room = v } }.only(s.reverb > 0)
            SwitchRow("airpods.max", "8D audio", "The music circles around your head. Made for headphones", s.orbit) { v in deck.change { $0.orbit = v } }
            SlideRow("arrow.trianglehead.2.clockwise.rotate.90", "Rotation time", "", s.orbitSeconds, 3...30, 1) { tf("{0} s", Int($0)) } set: { v in deck.change { $0.orbitSeconds = v } }.only(s.orbit)
            SetRow("arrow.uturn.backward", t("Back to normal"), t("Speed, pitch and effects as they came")) { Pill(t("Reset"), high: 36, size: 13.5) { withAnimation(.smooth) { deck.change { $0 = $0.styled("normal") } } } }.only(s.changed)
        }
    }
}

private struct Playback: View {
    @Environment(\.look) private var p
    var body: some View {
        let s = app.set, q = s.audioQuality
        Board("Loudness") {
            SwitchRow("speaker.wave.2.bubble", "Same loudness for every song", "Loud songs are turned down and quiet ones up, so you can leave the volume alone", s.sameLoudness) { v in app.change { $0.sameLoudness = v } }
            ChoiceRow("speaker.wave.3", "Loudness level", "Quiet keeps the most punch. Loud is closest to how most songs are made", s.loudnessLevel, [("quiet", "Quiet"), ("normal", "Normal"), ("loud", "Loud")]) { v in app.change { $0.loudnessLevel = v } }.only(s.sameLoudness)
        }
        Board("Speakers and headphones") {
            SetRow("hifispeaker", t("Output device"), t("The phone's own list of speakers, headphones and TVs")) { Outputs(color: p.light ? .black : .white).frame(width: 40, height: 40) }
            SwitchRow("headphones", "Pause when headphones are unplugged", "Or switched off, instead of going on through the speakers", s.pauseOnUnplug) { v in app.change { $0.pauseOnUnplug = v } }
        }
        Board("Song lists") { PickRow("hand.tap", "Tap on a song", "Play goes on through the list from there", s.tapSong, [("play", t("Plays it")), ("only", t("Plays only it")), ("next", t("Puts it next")), ("queue", t("Queues it"))]) { v in app.change { $0.tapSong = v } } }
        Board("Streaming") {
            ChoiceRow("waveform", "Music quality", q == "saver" ? "Opus, about 50 kbps: a third of the data. Songs kept on disk stay as they were downloaded." : q == "normal" ? "AAC, 128 kbps. Songs kept on disk stay as they were downloaded." : "Opus, about 150 kbps: the best YouTube gives. Songs kept on disk stay as they were downloaded.", q, [("high", "High"), ("normal", "Normal"), ("saver", "Data saver")]) { v in app.change { $0.audioQuality = v } }
            let n = { _ = app.locals; return Local.losslessCount }()
            SwitchRow("waveform.badge.plus", "Lossless", n == 0 ? t("Plays your own FLAC, ALAC or WAV of a song instead of the stream, and leaves it as it is. There are none on this phone yet: add some in Settings, Your files. YouTube itself has no lossless music")
                : n == 1 ? t("Plays your own lossless file of a song instead of the stream, and leaves it as it is. You have one. YouTube itself has no lossless music")
                : tf("Plays your own lossless files of a song instead of the stream, and leaves them as they are. You have {0}. YouTube itself has no lossless music", n), s.lossless) { v in app.change { $0.lossless = v } }
        }
    }
}

// MARK: - lyrics

struct LyricsRows: View {
    @Environment(\.look) private var p
    var body: some View {
        let s = app.set, l = s.lyrics, some = deck.current != nil && !verses.lines.isEmpty
        Board("Appearance") {
            SlideRow("textformat.size", "Text size", "", l.size, 60...160, 5) { "\(Int($0))%" } set: { v in app.change { $0.lyrics.size = v } }
            SlideRow("arrow.up.and.down.text.horizontal", "Distance between lines", "", l.gap, 20...300, 5) { "\(Int($0))%" } set: { v in app.change { $0.lyrics.gap = v } }
            SlideRow("drop.halffull", "Blur", "On the lines not being sung", l.blur, 0...200, 5) { "\(Int($0))%" } set: { v in app.change { $0.lyrics.blur = v } }
            SwitchRow("eye.slash", "Hide the buttons while you read", "A tap brings them back", s.barHides) { v in app.change { $0.barHides = v } }
            SlideRow("clock", "Hide after", "", s.barSeconds, 1...15, 0.5) { tf("{0} s", String(format: "%.1f", $0)) } set: { v in app.change { $0.barSeconds = v } }.only(s.barHides)
            SetRow("arrow.uturn.backward", t("Reset to default"), t("Restores the original settings of this section")) { Pill(t("Reset"), high: 36, size: 13.5) { withAnimation(.smooth) { app.change { $0.lyrics = LyricsLook() } } } }.only(l != LyricsLook())
        }
        Board("Current song") {
            SetRow("timer", t("Timing"), t("Nudge the lyrics when they run ahead or behind. It's remembered")) {
                HStack(spacing: 2) {
                    nudge("minus", t("The lyrics come late: show them sooner"), -0.1)
                    Button { verses.shift(0) } label: { Text(tf("{0} s", String(format: "%+.1f", verses.shift))).font(type(14, 700)).monospacedDigit().foregroundStyle(p.accent).contentTransition(.numericText()) }.buttonStyle(.press(0.9)).accessibilityLabel(t("Reset"))
                    nudge("plus", t("The lyrics come early: show them later"), 0.1)
                }
            }
            .only(some)
            PickRow("globe", "Lyrics source", "Wrong or badly timed? Try another place's", "\(verses.pick)", verses.all.enumerated().map { i, x in ("\(i)", "\(x.from) · \(t(["word by word", "line by line", "not timed"][min(max(x.kind, 0), 2)]))") }) { verses.choose(Int($0) ?? 0) }.only(some)
        }
        Board("All songs") {
            ChoiceRow("magnifyingglass", "Preferred lyrics source", "Best takes whichever is timed best. Each song can have its own", s.lyricsFirst, [("auto", "Best"), ("netease", "NetEase"), ("lrclib", "LRCLIB"), ("youtube", "YouTube")]) { v in app.change { $0.lyricsFirst = v } }
            SwitchRow("translate", "Translate lyrics", "Shown under each line. The words are sent to Google Translate, nothing else", s.translateLyrics) { v in app.change { $0.translateLyrics = v }; verses.translate() }
            PickRow("character.book.closed", "Translate to", "", s.translateTo, Lang.all) { v in app.change { $0.translateTo = v }; verses.translate() }
        }
    }
    private func nudge(_ icon: String, _ label: String, _ by: Double) -> some View { Button { withAnimation(.smooth(duration: 0.2)) { verses.shift(by) } } label: { Image(systemName: icon).font(.system(size: 14, weight: .bold)).foregroundStyle(p.text).frame(width: 36, height: 36).contentShape(.rect) }.buttonStyle(.press(0.85)).buttonRepeatBehavior(.enabled).accessibilityLabel(label) }
}

// MARK: - covers

private struct CoversPage: View {
    @State private var picking = false
    @State private var photo: PhotosPickerItem? = nil
    var body: some View {
        let s = app.set, mixes = app.home.shelves.flatMap(\.items).filter { $0.kind == .mix }.prefix(3)
        Board("Mixes") {
            if !mixes.isEmpty { HStack(spacing: 12) { ForEach(Array(mixes), id: \.key) { TileCover(tile: $0).aspectRatio(1, contentMode: .fit).clipShape(.rect(cornerRadius: 15, style: .continuous)) } }.padding(16) }
            SwitchRow("circle.grid.3x3.fill", "Dotted", "The picture as dots in one color. Off shows it in full", s.mixDots) { v in app.change { $0.mixDots = v } }
            SwitchRow("paintpalette", "Dynamic Color", "In the background's color, changing along with it", s.mixDynamic) { v in app.change { $0.mixDynamic = v } }
            SwitchRow("textformat", "Name on the cover", "The mix's name in big letters", s.mixNames) { v in app.change { $0.mixNames = v } }
            SwitchRow("photo", "Your own picture", "One picture of yours on every mix", s.mixOwn) { if $0 { picking = true } else { app.change { $0.mixOwn = false } } }
        }
        .photosPicker(isPresented: $picking, selection: $photo, matching: .images).onChange(of: photo) { _, i in keepPicture(i, "mix") { u in app.change { $0.mixOwn = true; $0.mixImage = u } } }
        Board("Playlists without a picture") {
            HStack(spacing: 10) { ForEach([(0, 212, "Late night"), (1, 318, "Party"), (4, 38, "On the road"), (5, 262, "Focus")], id: \.0) { a, h, n in Cover(url: "wave:\(a):\(h)|\(t(n))", px: 300).aspectRatio(1, contentMode: .fit).clipShape(.rect(cornerRadius: 13, style: .continuous)) } }.padding(16)
            SwitchRow("circle.grid.3x3.fill", "Dotted", "Yield's covers as dots, like the mixes", s.listDots) { v in app.change { $0.listDots = v } }
            SwitchRow("paintpalette", "Dynamic Color", "In the background's color, changing along with it", s.listDynamic) { v in app.change { $0.listDynamic = v } }
            SwitchRow("textformat", "Name on the cover", "The playlist's name in big letters", s.listNames) { v in app.change { $0.listNames = v } }
        }
        Board("Genre cards, in Explore and Search") {
            SwitchRow("circle.grid.3x3.fill", "Dotted", "Drawn in dots. Off is a plain color", s.genreDots) { v in app.change { $0.genreDots = v } }
            SwitchRow("paintpalette", "Dynamic Color", "In the background's color instead of each genre's own", s.genreDynamic) { v in app.change { $0.genreDynamic = v } }
            SwitchRow("guitars", "Icons", "A picture of the genre, like a guitar for Blues", s.genreIcons) { v in app.change { $0.genreIcons = v } }
            SwitchRow("textformat", "Names", "The genre's name in big letters", s.genreNames) { v in app.change { $0.genreNames = v } }
        }
        Board("From other apps") { SwitchRow("square.3.layers.3d", "Logo of the service on covers", "In the corner of what you brought in from Spotify, Apple Music and others", s.serviceCorner) { v in app.change { $0.serviceCorner = v } } }
    }
}

// MARK: - recommendations

private struct TastePage: View {
    /// How much of what you play is each type of music.
    @State private var share: [String: Double] = [:]
    @State private var asking = false
    @Environment(\.look) private var p

    var body: some View {
        let _ = app.turned, s = app.set.taste
        Board {
            SlideRow("sparkles", "Familiar or new", "How much of your mixes you haven't heard yet", s.fresh, 0...100, 5) { v in t(v == 0 ? "Only known" : v < 35 ? "Familiar" : v <= 65 ? "Balanced" : v < 100 ? "Mostly new" : "Only new") } set: { v in taste { $0.fresh = v } }
            SlideRow("chart.bar", "Hits or deep cuts", "What everybody plays, or songs and artists fewer people know", s.depth, 0...100, 5) { v in t(v < 20 ? "Hits only" : v < 45 ? "Hits" : v <= 55 ? "Balanced" : v <= 80 ? "Deeper" : "Deep cuts") } set: { v in taste { $0.depth = v } }
            ChoiceRow("binoculars", "Discovery range", "Close stays with artists much like yours. Far goes on to the ones like those", s.reach, [("close", "Near"), ("normal", "Normal"), ("far", "Far")]) { v in taste { $0.reach = v } }
            ChoiceRow("person.2", "Artist repeats in a mix", "How often the same artist may appear", s.repeats, [("little", "Rarely"), ("normal", "Normal"), ("lots", "Often")]) { v in taste { $0.repeats = v } }
            ChoiceRow("clock.arrow.circlepath", "Adapts to your taste", "Quickly: this week counts most. Slowly: the last few months do", s.pace, [("slow", "Slowly"), ("normal", "Normal"), ("quick", "Quickly")]) { v in taste { $0.pace = v } }
            SlideRow("music.note.list", "Songs in a mix", "", Double(s.mixLength), 15...100, 5) { tf("{0} songs", Int($0)) } set: { v in taste { $0.mixLength = Int(v) } }
            SwitchRow("e.square", "Explicit songs", "Off keeps them out of mixes, radio and Explore", s.explicit) { v in taste { $0.explicit = v } }
        }
        Board("AI music") {
            SwitchRow("eye.slash", "Hide AI music", "Out of Search, Explore, Home, mixes and radio. In your playlists, albums and library it's gray and doesn't play", s.aiHide) { v in taste { $0.aiHide = v } }
            SwitchRow("tag", "Show the AI tag", "A small AI next to the title, like the E for explicit songs", s.aiTag) { v in app.change { $0.taste.aiTag = v } }
            SwitchRow("list.bullet.rectangle", "Also use a community list", "People keep it by hand. It can be wrong", s.aiList) { v in taste { $0.aiList = v } }
            Words(t("Yield doesn't guess: it asks YouTube whether a song has its AI label. YouTube hasn't come to every song yet, so some are missing.") + (s.aiHide || s.aiTag ? app.aiSoFar.some.map { " " + $0 } ?? "" : ""))
        }
        styles(s)
        refused
        skipped
        newMusic
        Board("Recommendations are based on") {
            SwitchRow("play", "Songs you play", "A whole song counts more than half of one", s.usePlays) { v in taste { $0.usePlays = v } }
            SwitchRow("forward.end", "Songs you skip", "A song you skip again and again isn't picked anymore. An artist only counts less if you skip most of their songs", s.useSkips) { v in taste { $0.useSkips = v } }
            SwitchRow("heart", "Liked Songs", "", s.useLiked) { v in taste { $0.useLiked = v } }
            SwitchRow("music.note.list", "Your playlists", "", s.usePlaylists) { v in taste { $0.usePlaylists = v } }
            SureRow("clock.arrow.trianglehead.counterclockwise.rotate.90", "Listening history", t("Kept on this phone only. It also keeps shuffle fresh"), button: "Clear", asks: "Forget it all?") {
                let old = app.heard
                app.heard = []
                Store.save("listening.json") { .array([]) }
                let was = sync.clear(Store.now())
                app.learnHabits()
                app.offer(t("Listening history cleared. Tap to undo")) { app.heard = old; Store.save("listening.json") { old.json }; sync.clear(was); app.learnHabits() }
            }
        }
        Board("Sections on Home") {
            ChoiceRow("arrow.clockwise", "New picks", "The round arrow on Home gets new ones any time", s.newPicks, [("daily", "Every day"), ("start", "Every start"), ("asked", "When I ask")]) { v in taste { $0.newPicks = v } }
            ForEach(Home.ROWS, id: \.0) { k, about in SwitchRow("rectangle.grid.1x2", k, about, !s.hiddenRows.contains(k)) { on in app.change { if on { $0.taste.hiddenRows.removeAll { $0 == k } } else { $0.taste.hiddenRows.append(k) } } } }
        }
        Board("Explore and autoplay") {
            PickRow("globe", "Charts", "Whose top albums and artists Explore shows", s.charts, [("", t("Same as the system"))] + Explore.COUNTRIES.map { ($0.0, t($0.1).capital) }) { v in app.change { $0.taste.charts = v }; app.loadExplore() }
            SwitchRow("infinity", "Keep playing", "When the queue runs out, songs picked for you go on", s.keepPlaying) { v in app.change { $0.taste.keepPlaying = v } }
            SwitchRow("shuffle", "Fresh shuffle", "Songs you haven't heard lately come first. Off is pure chance", s.freshShuffle) { v in app.change { $0.taste.freshShuffle = v } }
            SwitchRow("wand.and.sparkles", "Smart shuffle", "Tap shuffle twice, and songs like the ones in the list are mixed in", s.smartShuffle) { v in app.change { $0.taste.smartShuffle = v } }
            ChoiceRow("number", "Songs mixed in", "One in every few songs comes from outside the list", "\(s.smartEvery)", [("2", "1 in 3"), ("3", "1 in 4"), ("4", "1 in 5")]) { v in app.change { $0.taste.smartEvery = Int(v) ?? 2 } }.only(s.smartShuffle)
        }
        Pill(t("Back to how it came"), "arrow.uturn.backward", high: 44, size: 14.5) { asking = true }.padding(16).confirmationDialog(t("Reset it all?"), isPresented: $asking, titleVisibility: .visible) { Button(t("Confirm"), role: .destructive) { taste { $0 = Taste(charts: $0.charts) } }; Button(t("Ignore"), role: .cancel) {} }
            .task { await learn() }
    }

    private func learn() async {
        let h = app.heard, l = app.liked, lib = app.everySong
        var r = app.set.taste
        r.styles = [:]
        let rules = r
        func sum(_ s: [String: Double]) -> [String: Double] { var by: [String: Double] = [:]; for (a, p) in s { if let k = Styles.of(a) { by[k, default: 0] += p } }; let all = max(by.values.reduce(0, +), 1e-9); return by.mapValues { $0 / all } }
        let s = await Task.detached { Home.scores(h, l, lib, rules) }.value
        share = sum(s)
        await Task.detached { await Styles.learn(s.sorted { $0.value > $1.value }.map(\.key), 40) }.value
        withAnimation(.smooth) { share = sum(s) }
    }

    private func styles(_ s: Taste) -> some View {
        let state = { (k: String) -> String in Not.rules.style(k) ? "never" : s.styles[k] ?? "normal" }
        let mine = Array(Styles.all.filter { (share[$0] ?? 0) >= 0.02 || ["more", "less"].contains(state($0)) }.sorted { (share[$0] ?? 0) > (share[$1] ?? 0) }.prefix(8)), others = Styles.all.filter { !mine.contains($0) }
        return Board("Types of music") {
            ForEach(mine, id: \.self) { k in
                let part = share[k] ?? 0
                ChoiceRow("guitars", k, part >= 0.005 ? tf("{0}% of what you play", max(Int((part * 100).rounded()), 1)) : "Not in what you play", state(k), [("never", "Never"), ("less", "Less"), ("normal", "Normal"), ("more", "More")]) { app.setStyle(k, $0) }
            }
            VStack(spacing: 0) {
                Words(t("Tap any of these to leave it out of everything picked for you"))
                Lines { ForEach(others, id: \.self) { k in let off = state(k) == "never"; Plate(text: t(k), off: off) { app.setStyle(k, off ? "normal" : "never") } } }.padding(.horizontal, 14).padding(.bottom, 14)
            }
        }
    }

    private var refused: some View {
        let all = Not.entries, shown = all.filter { $0.kind != .style }
        return Board("Not interested") {
            VStack(alignment: .leading, spacing: 0) {
                Words(all.isEmpty ? t("Nothing yet. Hold a song, album, artist or mix down and open Not Interested") : tf("{0} kept out of everything Yield picks. Tap one to allow it again", all.count))
                if !shown.isEmpty { Lines { ForEach(shown, id: \.self) { e in Plate(text: e.shown, detail: e.detail, close: true) { withAnimation(.smooth) { app.allowAgain(e) } } } }.padding(.horizontal, 14).padding(.bottom, 14) }
            }
            if !all.isEmpty { SureRow("arrow.uturn.backward", "Allow all again", "", button: "Allow all", asks: "Allow it all?") { app.allowAll(); app.done(t("Everything can be picked again")) } }
        }
    }

    /// What's left out because it's skipped again and again.
    @ViewBuilder private var skipped: some View {
        let _ = app.skips, all = Habits.now.list
        if !all.isEmpty {
            Board("Skipped too often") {
                VStack(alignment: .leading, spacing: 0) {
                    Words(t("Yield doesn't pick these for now, because you keep skipping them. Tap one to give it another chance"))
                    Lines { ForEach(all.prefix(40)) { e in Plate(text: e.name, detail: e.who, close: true) { withAnimation(.smooth) { app.anotherChance(e.id) } } } }.padding(.horizontal, 14).padding(.bottom, 14)
                }
            }
        }
    }

    private var newMusic: some View {
        let s = app.set, who = news.artists.filter(\.chosen)
        return Board("New music") {
            SwitchRow("bell", "Notify me about new music", "An album, EP or single by an artist you follow. Yield looks every few hours", s.newMusic) { v in app.change { $0.newMusic = v }; if v { news.watch() } }
            ChoiceRow("person.wave.2", "From", "", s.newMusicFrom, [("followed", "Artists I follow"), ("played", "Also who I play a lot")]) { v in app.change { $0.newMusicFrom = v } }.only(s.newMusic)
            DoRow("square.stack", "New releases", t("Everything found so far, on one page")) { app.go(.releases, name: t("New music")) }
            SetRow("arrow.clockwise", t("Check now")) { if news.busy { ProgressView() } else { Pill(t("Check now"), high: 36, size: 13.5) { news.check(asked: true) } } }
            if who.isEmpty { Words(t("You don't follow anyone yet. The bell on an artist's page does it")) } else { Lines { ForEach(who) { a in Plate(text: a.name, close: true) { withAnimation(.smooth) { news.unfollow(a.id) } } } }.padding(14) }
        }
    }
}
/// A small plate to tap. `off`: crossed out.
private struct Plate: View {
    let text: String
    var detail = "", off = false, close = false
    let act: () -> Void
    @Environment(\.look) private var p
    var body: some View {
        Button(action: act) {
            HStack(spacing: 6) { Text(text).font(type(13, 600)).foregroundStyle(p.text).strikethrough(off); if !detail.isEmpty { Text(detail).font(type(13)).foregroundStyle(p.subtle) }; if close { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(p.subtle) } }
                .lineLimit(1).padding(.horizontal, 12).frame(height: 33).background(p.chip, in: .capsule).opacity(off ? 0.5 : 1)
        }
        .buttonStyle(.press(0.93)).animation(.smooth(duration: 0.2), value: off)
    }
}

// MARK: - your files, import, storage, about

private struct LocalPage: View {
    @State private var picking = false
    var body: some View {
        Board {
            DoRow("plus", "Add music files", t("MP3, M4A, AAC, FLAC, ALAC, WAV and others. They're copied into Yield")) { picking = true }
            DoRow("folder", "Yield's folder", t("Or put them into the Yield folder in the Files app: whatever is in it shows up here")) { app.browse("shareddocuments://\(Local.folder.path)") }
            if !app.locals.isEmpty { DoRow("music.note", "Your music", app.many(app.locals.count)) { app.go(.local, name: t("Your own music")) } }
            SetRow("arrow.clockwise", t("Scan again"), t("After you've copied new songs to the phone")) { Pill(t("Check now"), high: 36, size: 13.5) { app.findLocals(); app.done(t("Looking for new songs")) } }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.audio], allowsMultipleSelection: true) { r in if case .success(let f) = r { app.work({ await OwnMusic.take(f) }) { r in let n = (try? r.get()) ?? 0; app.findLocals(); if n > 0 { app.done(n == 1 ? t("1 song added") : tf("{0} songs added", n)) } } } }
    }
}

private struct ImportPage: View {
    @State private var text = ""
    @State private var picking = false
    @State private var found: Library? = nil
    @Environment(\.look) private var p
    var body: some View {
        paste(Links.parse(text))
        Board("Songs to check") {
            SwitchRow("checklist", "Verify songs after an import", "Each one is looked up on YouTube. You can go through the ones that may be wrong", app.set.importCheck) { v in app.change { $0.importCheck = v } }
            if app.doubts.contains(where: { !$0.settled }) { DoRow("questionmark.circle", "Review them", app.doubtNote) { app.sheet = .review } }
        }
        other
        Board("Works with") {
            HStack { ForEach(Service.allCases, id: \.self) { s in Emblem.of(s, small: true).fill(p.text.opacity(0.85)).frame(width: 28, height: 28).frame(maxWidth: .infinity).accessibilityLabel(s.name) } }.padding(.vertical, 20).padding(.horizontal, 12)
            Words("\(t("You can also share a link from the other app straight to Yield.")) \(t("A link also works in Search: paste it there."))")
        }
    }

    private func paste(_ link: WebLink?) -> some View {
        let says = link.map { t($0.describe) } ?? t(text.isBlank ? "Playlists and albums are added to your library. Songs play right away." : "That isn't a link Yield can open. Copy the share link of a playlist, album or song.")
        return Board {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 11) {
                    if let link { Emblem.of(link.service, small: true).fill(Color(RGB(0xFF000000 | link.service.color))).frame(width: 20, height: 20) } else { Image(systemName: "link").font(.system(size: 16, weight: .semibold)).foregroundStyle(p.subtle) }
                    TextField(t("Paste a link"), text: $text).font(type(16)).textContentType(.URL).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.go).onSubmit { bring(link) }
                    if text.isEmpty { PasteButton(payloadType: String.self) { s in DispatchQueue.main.async { text = s.first?.trimmed ?? "" } }.labelStyle(.iconOnly).buttonBorderShape(.capsule).tint(p.accent.opacity(0.9)) }
                    else { Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(p.subtle) }.accessibilityLabel(t("Clear")) }
                }
                .padding(.leading, 16).padding(.trailing, 10).frame(height: 50).background(p.raised, in: .capsule)
                Text(says).font(type(13.2)).lineSpacing(2).foregroundStyle(link != nil ? p.accent : p.subtle).padding(.horizontal, 5)
                Pill(t("Import"), "square.and.arrow.down", strong: true, wide: true) { bring(link) }.only(link != nil)
            }
            .padding(14)
        }
    }

    /// What another Yield keeps.
    private var other: some View {
        Board("From another Yield") { DoRow("externaldrive.badge.plus", "Bring a library along", t("Pick the files or the folder another Yield keeps its library in: likes, playlists, what you've played")) { picking = true } }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.json, .folder], allowsMultipleSelection: true) { r in if case .success(let files) = r { read(files) } }
            .confirmationDialog(t("Bring this library along?"), isPresented: Binding(get: { found != nil }, set: { if !$0 { found = nil } }), titleVisibility: .visible, presenting: found) { l in
                Button(t("Confirm")) { app.bring(l); app.done(t("Your library is here")) }
                Button(t("Ignore"), role: .cancel) {}
            } message: { l in Text(ImportPage.inside(l)) }
    }
    private func read(_ files: [URL]) {
        // (Everything another Yield saved as one file is taken on the page that makes them.)
        if files.count == 1, files[0].lastPathComponent.hasPrefix("Yield ") { carry.open(files[0]); return open("carry") }
        app.work({ () -> Library in
            let open = files.filter { $0.startAccessingSecurityScopedResource() }
            defer { open.forEach { $0.stopAccessingSecurityScopedResource() } }
            return Library.read(files)
        }) { r in if let l = try? r.get(), !l.isEmpty { found = l } else { app.fail(t("There's no library in what you picked")) } }
    }
    private static func inside(_ l: Library) -> String {
        let all: [(String, Int)] = [("liked songs", l.liked.count), ("playlists", l.playlists.count + l.kept.count), ("songs you've played", l.heard.count), ("artists", l.artists.count)]
        return all.filter { $0.1 > 0 }.map { "\(thousands($0.1)) \(t($0.0))" }.joined(separator: ", ")
    }
    private func bring(_ link: WebLink?) { if link != nil { app.bringIn(text); text = "" } }
}

private func sized(_ b: Int) -> String { let mb = Double(b) / 1_048_576; return mb >= 1000 ? String(format: "%.1f GB", mb / 1024) : "\(Int(mb.rounded())) MB" }
private let STEPS = [0, 100, 250, 300, 500, 1024, 2048, 5120, 10240, 20480]

private struct StoragePage: View {
    @State private var sizes = [0, 0, 0]
    @State private var again = 0
    @Environment(\.look) private var p
    var body: some View {
        let s = app.set, kept = { _ = loads.version; return Offline.count }(), all = max(sizes.reduce(0, +), 1)
        Board { SwitchRow("wifi.slash", "Offline mode", "Only what's on this phone plays: downloads, your files and cached songs. Nothing is asked of the internet", s.offlineMode) { app.setOffline($0) } }
        Board {
            VStack(alignment: .leading, spacing: 0) {
                HStack { Text(t("On this phone")).font(type(15.5, 700)).foregroundStyle(p.text); Spacer(); Text(sized(sizes.reduce(0, +))).font(type(15, 700)).foregroundStyle(p.accent) }
                GeometryReader { g in HStack(spacing: 0) { ForEach(0..<3, id: \.self) { i in Rectangle().fill(p.accent.opacity([1, 0.62, 0.34][i])).frame(width: g.size.width * CGFloat(sizes[i]) / CGFloat(all)) } } }.frame(height: 13).background(p.raised).clipShape(.capsule).padding(.vertical, 13)
                ForEach(Array(["Downloads", "Song cache", "Covers"].enumerated()), id: \.offset) { i, n in HStack(spacing: 10) { Circle().fill(p.accent.opacity([1, 0.62, 0.34][i])).frame(width: 9, height: 9); Text(t(n)).font(type(13.5)).foregroundStyle(p.subtle); Spacer(); Text(sized(sizes[i])).font(type(13.5, 700)).foregroundStyle(p.text) }.padding(.vertical, 3) }
            }
            .padding(17)
        }
        .task(id: "\(again) \(loads.version)") { let n = await Task.detached { [Offline.size(), Cache.size(), Pictures.size() + Covers.size()] }.value; withAnimation(.smooth) { sizes = n } }
        Board("Downloads") {
            if kept == 0 { SetRow("arrow.down.circle", t("Downloaded songs"), t("None yet. Download a song from its menu, or a whole playlist with the arrow at the top of its page.")) } else { DoRow("arrow.down.circle", "Downloaded songs", app.many(kept)) { app.go(.downloads, name: t("Offline songs")) } }
            SwitchRow("quote.bubble", "Download lyrics too", "Songs you download keep their lyrics, so they show without the internet", s.downloadLyrics) { v in app.change { $0.downloadLyrics = v }; if v { loads.lyrics() } }
            if kept > 0 { SureRow("trash", "Remove all downloads", t("The songs stay in your playlists, and play from the internet again"), button: "Remove all", asks: "Remove them all?") { loads.remove(Offline.songs()); again += 1 } }
        }
        Board("Song cache") {
            SureRow("clock.arrow.circlepath", "Recently played songs", s.cacheLimitMb <= 0 ? t("Off: a song is only kept while it plays") : tf("{0} of {1} · keeps the songs you play most and the next one up", sized(sizes[1]), sized(s.cacheLimitMb << 20)), button: "Clear", asks: "Clear it?") { Cache.clear(); again += 1; app.done(t("Song cache cleared")) }
            SlideRow("internaldrive", "Maximum size", "More lets the songs you replay start instantly", Double(STEPS.firstIndex { $0 >= s.cacheLimitMb } ?? 0), 0...Double(STEPS.count - 1), 1) { $0 == 0 ? t("Off") : sized(STEPS[Int($0)] << 20) } set: { v in app.change { $0.cacheLimitMb = STEPS[Int(v)] } }
            SureRow("photo", "Covers", t("Kept on disk so pages open faster"), button: "Clear", asks: "Clear it?") { Pictures.shared.clear(); Covers.clear(); again += 1; app.done(t("Covers cleared")) }
        }
    }
}

private struct AboutPage: View {
    @Environment(\.look) private var p
    var body: some View {
        Card()
        Board { SetRow("arrow.triangle.2.circlepath", "Yield \(Updates.mine)", updates.status) { if updates.looking { ProgressView() } else { Pill(t(updates.new != nil ? "Open" : "Check now"), high: 36, size: 13.5) { if updates.new != nil { app.sheet = .update } else { updates.look(asked: true) } } } } }
        Board { Button { app.browse("https://ko-fi.com/yesd3v") } label: { HStack(spacing: 0) { Emblem.kofi.fill(p.accent, style: FillStyle(eoFill: true)).frame(width: 24, height: 24).padding(.trailing, 15); VStack(alignment: .leading, spacing: 2) { Text(t("Support me on Ko-fi")).font(type(15.5, 600)).foregroundStyle(p.text); Text(t("Yield and everything else I make is free, and I don't earn anything from it")).font(type(12.8)).foregroundStyle(p.subtle) }; Spacer(minLength: 12); Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.faint) }.multilineTextAlignment(.leading).padding(.horizontal, 17).padding(.vertical, 12) }.buttonStyle(.press(0.985)) }
        Board {
            DoRow("globe", "Website", "yesdev.net/yield") { app.browse("https://yesdev.net/yield/") }
            DoRow("doc.text", "License", t("The Yield License 3.0")) { app.go(.setting("license"), name: t("License")) }
            DoRow("doc.on.doc", "Third-party notices", t("What Yield is built with")) { app.go(.setting("notices"), name: t("Third-party notices")) }
            DoRow("text.page.badge.magnifyingglass", "Open the log", t("What happened lately, for when something doesn't work")) { app.go(.setting("log"), name: t("The log")) }
            SwitchRow("number", "Stats for nerds", "What the playing song is made of and what's done to it, in the player", app.set.showStats) { v in app.change { $0.showStats = v } }
        }
        Board {
            Words(t("Music: YouTube Music. Imports read the public pages of Spotify, Apple Music, YouTube Music, Amazon Music, SoundCloud and Deezer. Charts: Apple Music."))
            Words(t("Lyrics: NetEase Cloud Music (word by word), LRCLIB and YouTube Music."))
            Words(t("Copyright © 2026 YesD3v. All rights reserved. Under the Yield License 3.0: look at the code and change it for yourself, but don't publish, rebrand or sell it. With absolutely no warranty."))
        }
    }
}

/// Yield's own card: black, with its mark all over, each one's arm reaching into the next.
private struct Card: View {
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Canvas { c, s in
                c.fill(Path(CGRect(origin: .zero, size: s)), with: .color(Color(white: 0.024)))
                let k: CGFloat = 0.36, step = 153 * k, a = CGFloat.pi / 4, mark = Emblem.mark
                for i in -14...14 {
                    for j in -14...14 {
                        let gx = CGFloat(i) * step * 0.866, gy = CGFloat(j) * step + CGFloat(i) * step * 0.5, x = s.width / 2 + gx * cos(a) - gy * sin(a), y = s.height / 2 + gx * sin(a) + gy * cos(a)
                        if x < -40 || x > s.width + 40 || y < -40 || y > s.height + 40 { continue }
                        var one = c
                        one.translateBy(x: x, y: y); one.rotate(by: .degrees(45))
                        one.fill(mark.path(in: CGRect(x: -86 * k, y: -94 * k, width: 172 * k, height: 158 * k)), with: .color(Color(white: 0.103)))
                    }
                }
            }
            LinearGradient(stops: [.init(color: .black.opacity(0.86), location: 0), .init(color: .black.opacity(0.62), location: 0.45), .init(color: .clear, location: 0.95)], startPoint: .leading, endPoint: .trailing)
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.1), location: 0.55), .init(color: .black.opacity(0.75), location: 1)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 2) {
                Emblem.mark.fill(.white).frame(width: 48, height: 44)
                Spacer()
                Text("Yield").font(type(42, 700, wide: 1.24)).foregroundStyle(.white)
                Text("\(t("Version")) \(Updates.mine)").font(type(13.5, 600)).foregroundStyle(.white.opacity(0.78))
                Text(t("A native music player. No ads, unlimited skips, no account and no tracking.")).font(type(13.5)).lineSpacing(2).foregroundStyle(.white.opacity(0.62)).padding(.top, 4).padding(.trailing, 40)
            }
            .padding(24)
        }
        .frame(height: 256).clipShape(.rect(cornerRadius: 28, style: .continuous)).overlay { RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.white.opacity(0.09)) }.padding(.horizontal, 16).padding(.top, 14)
    }
}

/// A long text: the license, the notices, what's in the log.
private struct Legal: View {
    let page: String
    /// The lines end where they would on paper; here a sentence goes on as far as the screen lets it.
    nonisolated static func flow(_ all: [String]) -> [String] {
        var out: [String] = [], full = false
        for l in all {
            let s = l.trimmed
            if s.count > 7, s.allSatisfy({ $0 == "=" || $0 == "-" }) { full = false; continue } // (only a rule)
            let own = s.isEmpty || s.hasPrefix("- ") || s.hasPrefix("* ") || s.hasPrefix("(") || s.first!.isNumber
            if full, !own { out[out.count - 1] += " \(s)" } else { out.append(l) }
            full = l.count >= 62
        }
        return out
    }
    @State private var lines: [String] = []
    @Environment(\.look) private var p
    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) { ForEach(Array(lines.enumerated()), id: \.offset) { Text($1.isEmpty ? " " : $1).font(type(page == "log" ? 11.5 : 12.5)).foregroundStyle(p.subtle).textSelection(.enabled) } }.padding(.horizontal, SIDE).padding(.vertical, 14)
            .task {
                let page = page
                lines = await Task.detached { () -> [String] in
                    if page == "log" { let u = Store.local.appendingPathComponent("logs/yield.log"); return ((try? String(contentsOf: u, encoding: .utf8)) ?? "").components(separatedBy: "\n").suffix(300).reversed() }
                    guard let u = Bundle.main.url(forResource: page == "license" ? "LICENSE" : "THIRD-PARTY-NOTICES", withExtension: page == "license" ? nil : "txt") else { return [] }
                    return Legal.flow(((try? String(contentsOf: u, encoding: .utf8)) ?? "").replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n"))
                }.value
            }
    }
}
