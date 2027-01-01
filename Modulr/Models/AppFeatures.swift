import Foundation

/**
 * AppFeatures
 * Integrations that can be switched off in Settings, and the BPM and key
 * source. Stored in UserDefaults, first written by `just install`. All on
 * by default, with Modulr's analyzer as the source.
 */
final class AppFeatures: ObservableObject {
    static let shared = AppFeatures()

    enum DeckScreenLayout: String, CaseIterable, Identifiable {
        // One screen holding both decks.
        case oneScreen = "bar"
        // Two screens, one deck each.
        case twoScreens
        var id: String { rawValue }
        var label: String {
            switch self {
            case .oneScreen: return "Single screen"
            case .twoScreens: return "Double screen"
            }
        }
    }

    // How far the tempo fader moves the tempo either side of normal speed, as on a CDJ.
    enum TempoRange: String, CaseIterable, Identifiable {
        case six, ten, sixteen, wide
        var id: String { rawValue }
        var amount: Double {
            switch self {
            case .six: return 0.06
            case .ten: return 0.10
            case .sixteen: return 0.16
            case .wide: return 1
            }
        }
        var label: String { self == .wide ? "Wide" : "±\(Int(amount * 100))%" }

        // `offset` runs from -1 to 1 across the tempo fader's travel.
        func rate(atOffset offset: Double) -> Float { Float(1 + offset * amount) }
        func offset(ofRate rate: Float) -> Double { max(-1, min(1, (Double(rate) - 1) / amount)) }
    }

    enum CrossfaderCurve: String, CaseIterable, Identifiable {
        // Both decks at full level from the center; only the far side fades.
        case sharp
        // A constant-power blend, each deck about 3 dB down at the center.
        case smooth
        // The crossfader does nothing: both decks pass at full level, mixed on the channel faders alone.
        case off
        var id: String { rawValue }
        var label: String {
            switch self {
            case .sharp: return "Full level at the center"
            case .smooth: return "Smooth blend"
            case .off: return "Off"
            }
        }
    }

    // How large the track list's text is set in mixer view.
    enum ListTextSize: String, CaseIterable, Identifiable {
        case standard, large, extraLarge
        var id: String { rawValue }
        var label: String {
            switch self {
            case .standard: return "Standard"
            case .large: return "Large"
            case .extraLarge: return "Extra large"
            }
        }
    }

    enum SidebarSection: String, CaseIterable, Identifiable {
        case favorites, crates, playlists, usb, recordings, seek
        var id: String { rawValue }

        var title: String {
            switch self {
            case .favorites: return "Favorites"
            case .crates: return "Crates"
            case .playlists: return "Playlists"
            case .usb: return "USB"
            case .recordings: return "Recordings"
            case .seek: return "Seek"
            }
        }

        var systemImage: String {
            switch self {
            case .favorites: return "star"
            case .crates: return "shippingbox"
            case .playlists: return "music.note.list"
            case .usb: return "externaldrive"
            case .recordings: return "waveform"
            case .seek: return "magnifyingglass"
            }
        }

        static func order(from saved: [String]) -> [SidebarSection] {
            var named: [SidebarSection] = []
            for section in saved.compactMap(SidebarSection.init) where !named.contains(section) { named.append(section) }
            return named + allCases.filter { !named.contains($0) }
        }
    }

    enum WaveformRate: String, CaseIterable, Identifiable {
        case thirty, sixty, display
        var id: String { rawValue }
        var label: String {
            switch self {
            case .thirty: return "30 fps"
            case .sixty: return "60 fps"
            case .display: return "Display rate"
            }
        }
        var framesPerSecond: Double? {
            switch self {
            case .thirty: return 30
            case .sixty: return 60
            case .display: return nil
            }
        }
    }

    // The zooms a waveform can open at, and the sizes a beat jump can be, in beats.
    static let zoomChoices: [Double] = [1, 2, 4, 8, 16, 32, 64, 128]
    static let beatJumpSizes: [Double] = [1, 2, 4, 8, 16, 32, 64, 128]

    enum AnalysisSource: String, CaseIterable, Identifiable {
        case modulr, rekordbox
        var id: String { rawValue }
        var label: String { self == .modulr ? "Modulr" : "rekordbox, then Modulr" }
    }

    // Two-way playlist sync, relocations and cue transfer with rekordbox.
    @Published var rekordboxEnabled: Bool { didSet { defaults.set(rekordboxEnabled, forKey: Keys.rekordbox) } }
    // The Seek screen and Sockseek downloads.
    @Published var sockseekEnabled: Bool { didSet { defaults.set(sockseekEnabled, forKey: Keys.sockseek) } }
    // rekordbox hot cues, memory cues and loops drawn on the waveform.
    @Published var showCues: Bool { didSet { defaults.set(showCues, forKey: Keys.showCues) } }
    // rekordbox's beat grid drawn on the waveform.
    @Published var showGrid: Bool { didSet { defaults.set(showGrid, forKey: Keys.showGrid) } }
    // A controller's Load button starts the track playing instead of leaving it cued at its start.
    @Published var playOnLoad: Bool { didSet { defaults.set(playOnLoad, forKey: Keys.playOnLoad) } }
    // Each track's CUE point is saved and comes back when the track is loaded again.
    @Published var keepCuePoints: Bool { didSet { defaults.set(keepCuePoints, forKey: Keys.keepCuePoints) } }
    // A set hot cue starts a stopped deck playing from it.
    @Published var hotCuesPlay: Bool { didSet { defaults.set(hotCuesPlay, forKey: Keys.hotCuesPlay) } }
    // The memory cue arrows also move a deck that is playing.
    @Published var memoryCuesWhilePlaying: Bool {
        didSet { defaults.set(memoryCuesWhilePlaying, forKey: Keys.memoryCuesWhilePlaying) }
    }
    // The deck screen's layout, and the displays it uses by name; empty for none.
    @Published var deckScreenLayout: DeckScreenLayout {
        didSet { defaults.set(deckScreenLayout.rawValue, forKey: Keys.deckScreenLayout) }
    }
    // Where recorded mixes are saved; empty for the Recordings folder in Music.
    @Published var recordingsFolder: String { didSet { defaults.set(recordingsFolder, forKey: Keys.recordingsFolder) } }
    @Published var deckScreenDisplay: String { didSet { defaults.set(deckScreenDisplay, forKey: Keys.deckScreenDisplay) } }
    @Published var deckScreenSecondDisplay: String {
        didSet { defaults.set(deckScreenSecondDisplay, forKey: Keys.deckScreenSecondDisplay) }
    }
    // The displays the deck screen was on when it was last hidden, first screen then second, for showing it again.
    var deckScreenHiddenDisplays: [String] {
        get { defaults.stringArray(forKey: Keys.deckScreenHiddenDisplays) ?? [] }
        set { defaults.set(newValue, forKey: Keys.deckScreenHiddenDisplays) }
    }
    // After a Load, the deck screen goes from the track list back to the decks.
    @Published var decksAfterLoad: Bool { didSet { defaults.set(decksAfterLoad, forKey: Keys.decksAfterLoad) } }
    // The display stays awake while a deck screen is shown.
    @Published var deckScreenKeepsAwake: Bool {
        didSet { defaults.set(deckScreenKeepsAwake, forKey: Keys.deckScreenKeepsAwake) }
    }
    @Published var sectionOrder: [SidebarSection] {
        didSet { defaults.set(sectionOrder.map(\.rawValue), forKey: Keys.sectionOrder) }
    }
    // Do Not Disturb is on while a deck screen is shown.
    @Published var blockNotifications: Bool {
        didSet { defaults.set(blockNotifications, forKey: Keys.blockNotifications) }
    }
    // Deck B and the mixer show; off is the single deck. A controller turns it on as it connects.
    @Published var mixerMode: Bool { didSet { defaults.set(mixerMode, forKey: Keys.mixerMode) } }
    // The cue mix plays on the output's second stereo pair, a controller's headphone socket.
    @Published var headphoneCue: Bool { didSet { defaults.set(headphoneCue, forKey: Keys.headphoneCue) } }
    @Published var secondOutput: String { didSet { defaults.set(secondOutput, forKey: Keys.secondOutput) } }
    @Published var tempoRange: TempoRange { didSet { defaults.set(tempoRange.rawValue, forKey: Keys.tempoRange) } }
    // A tempo change keeps the track's key; off, the key moves with the tempo as a record's does.
    @Published var masterTempo: Bool { didSet { defaults.set(masterTempo, forKey: Keys.masterTempo) } }
    @Published var crossfaderCurve: CrossfaderCurve {
        didSet { defaults.set(crossfaderCurve.rawValue, forKey: Keys.crossfaderCurve) }
    }
    // New cues and loop ends land on the nearest beat of the track's grid.
    @Published var quantize: Bool { didSet { defaults.set(quantize, forKey: Keys.quantize) } }
    // The zoom a track's waveform opens at, on the single deck and in mixer view.
    @Published var singleDeckZoom: Double { didSet { defaults.set(singleDeckZoom, forKey: Keys.singleDeckZoom) } }
    @Published var mixerZoom: Double { didSet { defaults.set(mixerZoom, forKey: Keys.mixerZoom) } }
    // Each deck's hot cue, loop and jump pads in the bottom bar in mixer view, and the jump size they share.
    @Published var showPads: Bool { didSet { defaults.set(showPads, forKey: Keys.showPads) } }
    @Published var beatJumpSize: Double { didSet { defaults.set(beatJumpSize, forKey: Keys.beatJumpSize) } }
    @Published var renameAfter: Bool { didSet { defaults.set(renameAfter, forKey: Keys.renameAfter) } }

    func stepBeatJump(by steps: Int) {
        let sizes = Self.beatJumpSizes
        let index = sizes.firstIndex { $0 >= beatJumpSize } ?? sizes.count - 1
        beatJumpSize = sizes[min(sizes.count - 1, max(0, index + steps))]
    }

    // 0 is lightest, 1 heaviest.
    static let jogAdjustMiddle: Float = 0.5
    @Published var jogAdjust: Float { didSet { defaults.set(jogAdjust, forKey: Keys.jogAdjust) } }
    @Published var waveformRate: WaveformRate {
        didSet { defaults.set(waveformRate.rawValue, forKey: Keys.waveformRate) }
    }
    @Published var mixerListTextSize: ListTextSize {
        didSet { defaults.set(mixerListTextSize.rawValue, forKey: Keys.mixerListTextSize) }
    }
    @Published var analysisSource: AnalysisSource {
        didSet { defaults.set(analysisSource.rawValue, forKey: Keys.analysisSource) }
    }

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let rekordbox = "modulr.rekordboxEnabled"
        static let sockseek = "modulr.sockseekEnabled"
        static let analysisSource = "modulr.analysisSource"
        static let showCues = "modulr.showCues"
        static let showGrid = "modulr.showGrid"
        static let playOnLoad = "modulr.playOnLoad"
        static let keepCuePoints = "modulr.keepCuePoints"
        static let hotCuesPlay = "modulr.hotCuesPlay"
        static let memoryCuesWhilePlaying = "modulr.memoryCuesWhilePlaying"
        static let headphoneCue = "modulr.headphoneCue"
        static let secondOutput = "modulr.secondOutput"
        static let mixerMode = "modulr.mixerMode"
        static let deckScreenLayout = "modulr.deckScreenLayout"
        static let deckScreenDisplay = "modulr.deckScreenDisplay"
        static let recordingsFolder = "modulr.recordingsFolder"
        static let deckScreenSecondDisplay = "modulr.deckScreenSecondDisplay"
        static let deckScreenHiddenDisplays = "modulr.deckScreenHiddenDisplays"
        static let decksAfterLoad = "modulr.decksAfterLoad"
        static let deckScreenKeepsAwake = "modulr.deckScreenKeepsAwake"
        static let blockNotifications = "modulr.blockNotifications"
        // The setting the section order replaced: the one section the deck screen's list began with.
        static let deckScreenFirstSection = "modulr.deckScreenFirstSection"
        static let sectionOrder = "modulr.sectionOrder"
        static let crossfaderCurve = "modulr.crossfaderCurve"
        static let tempoRange = "modulr.tempoRange"
        static let masterTempo = "modulr.masterTempo"
        static let mixerListTextSize = "modulr.mixerListTextSize"
        static let waveformRate = "modulr.waveformRate"
        static let quantize = "modulr.quantise"
        static let singleDeckZoom = "modulr.singleDeckZoom"
        static let mixerZoom = "modulr.mixerZoom"
        static let showPads = "modulr.showPads"
        static let beatJumpSize = "modulr.beatJumpSize"
        static let renameAfter = "modulr.renameAfter"
        static let jogAdjust = "modulr.jogAdjust"
    }

    private init() {
        let d = UserDefaults.standard
        rekordboxEnabled = d.object(forKey: Keys.rekordbox) as? Bool ?? true
        sockseekEnabled = d.object(forKey: Keys.sockseek) as? Bool ?? true
        showCues = d.object(forKey: Keys.showCues) as? Bool ?? true
        showGrid = d.object(forKey: Keys.showGrid) as? Bool ?? true
        playOnLoad = d.bool(forKey: Keys.playOnLoad)
        keepCuePoints = d.object(forKey: Keys.keepCuePoints) as? Bool ?? true
        hotCuesPlay = d.object(forKey: Keys.hotCuesPlay) as? Bool ?? true
        memoryCuesWhilePlaying = d.bool(forKey: Keys.memoryCuesWhilePlaying)
        headphoneCue = d.object(forKey: Keys.headphoneCue) as? Bool ?? true
        secondOutput = d.string(forKey: Keys.secondOutput) ?? ""
        mixerMode = d.bool(forKey: Keys.mixerMode)
        deckScreenLayout = d.string(forKey: Keys.deckScreenLayout).flatMap(DeckScreenLayout.init) ?? .oneScreen
        deckScreenDisplay = d.string(forKey: Keys.deckScreenDisplay) ?? ""
        recordingsFolder = d.string(forKey: Keys.recordingsFolder) ?? ""
        deckScreenSecondDisplay = d.string(forKey: Keys.deckScreenSecondDisplay) ?? ""
        decksAfterLoad = d.object(forKey: Keys.decksAfterLoad) as? Bool ?? true
        deckScreenKeepsAwake = d.object(forKey: Keys.deckScreenKeepsAwake) as? Bool ?? true
        blockNotifications = d.bool(forKey: Keys.blockNotifications)
        // An older build saved the deck screen's first section by its title.
        let firstSection = d.string(forKey: Keys.deckScreenFirstSection)
            .flatMap { saved in SidebarSection.allCases.first { $0.title == saved } }
        sectionOrder = SidebarSection.order(from: d.stringArray(forKey: Keys.sectionOrder)
            ?? [firstSection?.rawValue].compactMap { $0 })
        crossfaderCurve = d.string(forKey: Keys.crossfaderCurve).flatMap(CrossfaderCurve.init) ?? .off
        tempoRange = d.string(forKey: Keys.tempoRange).flatMap(TempoRange.init) ?? .ten
        masterTempo = d.object(forKey: Keys.masterTempo) as? Bool ?? true
        quantize = d.object(forKey: Keys.quantize) as? Bool ?? true
        singleDeckZoom = d.object(forKey: Keys.singleDeckZoom) as? Double ?? 1
        mixerZoom = d.object(forKey: Keys.mixerZoom) as? Double ?? 64
        showPads = d.object(forKey: Keys.showPads) as? Bool ?? true
        beatJumpSize = d.object(forKey: Keys.beatJumpSize) as? Double ?? 32
        renameAfter = d.bool(forKey: Keys.renameAfter)
        jogAdjust = (d.object(forKey: Keys.jogAdjust) as? NSNumber)?.floatValue ?? Self.jogAdjustMiddle
        mixerListTextSize = d.string(forKey: Keys.mixerListTextSize).flatMap(ListTextSize.init) ?? .large
        waveformRate = d.string(forKey: Keys.waveformRate).flatMap(WaveformRate.init) ?? .sixty
        analysisSource = d.string(forKey: Keys.analysisSource).flatMap(AnalysisSource.init) ?? .modulr
    }

    // Environment for analyze.py: the naming settings plus the analysis
    // source. Read from UserDefaults, so safe off the main thread.
    static var pythonEnvironment: [String: String] {
        var env = NamingSettings.environment
        env["MODULR_ANALYSIS_SOURCE"] = UserDefaults.standard.string(forKey: Keys.analysisSource) ?? AnalysisSource.modulr.rawValue
        return env
    }
}
