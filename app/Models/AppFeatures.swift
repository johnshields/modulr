/**
 * AppFeatures
 * Manages optional integrations and playback preferences.
 */

import AppKit

final class AppFeatures: ObservableObject {
    static let shared = AppFeatures()

    enum DeckScreenLayout: String, CaseIterable, Identifiable {
        case oneScreen = "bar"
        case twoScreens
        var id: String { rawValue }
        var label: String {
            switch self {
            case .oneScreen: return "Single screen"
            case .twoScreens: return "Double screen"
            }
        }
    }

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

        func rate(atOffset offset: Double) -> Float { Float(1 + offset * amount) }
        func offset(ofRate rate: Float) -> Double { max(-1, min(1, (Double(rate) - 1) / amount)) }
    }

    enum CrossfaderCurve: String, CaseIterable, Identifiable {
        case sharp
        case smooth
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

    enum Appearance: String, CaseIterable, Identifiable {
        case light, dark, system
        var id: String { rawValue }
        var label: String {
            switch self {
            case .dark: return "Dark"
            case .light: return "Light"
            case .system: return "Match the Mac"
            }
        }

        var systemImage: String {
            switch self {
            case .dark: return "moon"
            case .light: return "sun.max"
            case .system: return "circle.lefthalf.filled"
            }
        }

        var appKit: NSAppearance? {
            switch self {
            case .dark: return NSAppearance(named: .darkAqua)
            case .light: return NSAppearance(named: .aqua)
            case .system: return nil
            }
        }
    }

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

    static let zoomChoices: [Double] = [1, 2, 4, 8, 16, 32, 64, 128]
    static let beatJumpSizes: [Double] = [1, 2, 4, 8, 16, 32, 64, 128]

    enum AnalysisSource: String, CaseIterable, Identifiable {
        case modulr, rekordbox
        var id: String { rawValue }
        var label: String { self == .modulr ? "Modulr" : "rekordbox, then Modulr" }
    }

    @Published var rekordboxEnabled: Bool { didSet { defaults.set(rekordboxEnabled, forKey: Keys.rekordbox) } }
    @Published var sockseekEnabled: Bool { didSet { defaults.set(sockseekEnabled, forKey: Keys.sockseek) } }
    @Published var showCues: Bool { didSet { defaults.set(showCues, forKey: Keys.showCues) } }
    @Published var showGrid: Bool { didSet { defaults.set(showGrid, forKey: Keys.showGrid) } }
    @Published var playOnLoad: Bool { didSet { defaults.set(playOnLoad, forKey: Keys.playOnLoad) } }
    @Published var keepCuePoints: Bool { didSet { defaults.set(keepCuePoints, forKey: Keys.keepCuePoints) } }
    @Published var hotCuesPlay: Bool { didSet { defaults.set(hotCuesPlay, forKey: Keys.hotCuesPlay) } }
    @Published var memoryCuesWhilePlaying: Bool {
        didSet { defaults.set(memoryCuesWhilePlaying, forKey: Keys.memoryCuesWhilePlaying) }
    }
    @Published var deckScreenLayout: DeckScreenLayout {
        didSet { defaults.set(deckScreenLayout.rawValue, forKey: Keys.deckScreenLayout) }
    }
    @Published var recordingsFolder: String { didSet { defaults.set(recordingsFolder, forKey: Keys.recordingsFolder) } }
    @Published var deckScreenDisplay: String { didSet { defaults.set(deckScreenDisplay, forKey: Keys.deckScreenDisplay) } }
    @Published var deckScreenSecondDisplay: String {
        didSet { defaults.set(deckScreenSecondDisplay, forKey: Keys.deckScreenSecondDisplay) }
    }
    var deckScreenHiddenDisplays: [String] {
        get { defaults.stringArray(forKey: Keys.deckScreenHiddenDisplays) ?? [] }
        set { defaults.set(newValue, forKey: Keys.deckScreenHiddenDisplays) }
    }
    @Published var decksAfterLoad: Bool { didSet { defaults.set(decksAfterLoad, forKey: Keys.decksAfterLoad) } }
    @Published var deckScreenKeepsAwake: Bool {
        didSet { defaults.set(deckScreenKeepsAwake, forKey: Keys.deckScreenKeepsAwake) }
    }
    @Published var sectionOrder: [SidebarSection] {
        didSet { defaults.set(sectionOrder.map(\.rawValue), forKey: Keys.sectionOrder) }
    }
    @Published var blockNotifications: Bool {
        didSet { defaults.set(blockNotifications, forKey: Keys.blockNotifications) }
    }
    @Published var mixerMode: Bool { didSet { defaults.set(mixerMode, forKey: Keys.mixerMode) } }
    @Published var headphoneCue: Bool { didSet { defaults.set(headphoneCue, forKey: Keys.headphoneCue) } }
    @Published var deckScreenTouch: Bool { didSet { defaults.set(deckScreenTouch, forKey: Keys.deckScreenTouch) } }
    @Published var offerRecordingTrim: Bool {
        didSet { defaults.set(offerRecordingTrim, forKey: Keys.offerRecordingTrim) }
    }
    @Published var secondOutput: String { didSet { defaults.set(secondOutput, forKey: Keys.secondOutput) } }
    @Published var tempoRange: TempoRange { didSet { defaults.set(tempoRange.rawValue, forKey: Keys.tempoRange) } }
    @Published var masterTempo: Bool { didSet { defaults.set(masterTempo, forKey: Keys.masterTempo) } }
    @Published var crossfaderCurve: CrossfaderCurve {
        didSet { defaults.set(crossfaderCurve.rawValue, forKey: Keys.crossfaderCurve) }
    }
    @Published var quantize: Bool { didSet { defaults.set(quantize, forKey: Keys.quantize) } }
    @Published var singleDeckZoom: Double { didSet { defaults.set(singleDeckZoom, forKey: Keys.singleDeckZoom) } }
    @Published var mixerZoom: Double { didSet { defaults.set(mixerZoom, forKey: Keys.mixerZoom) } }
    @Published var showPads: Bool { didSet { defaults.set(showPads, forKey: Keys.showPads) } }
    @Published var showInspector: Bool { didSet { defaults.set(showInspector, forKey: Keys.showInspector) } }
    @Published var beatJumpSize: Double { didSet { defaults.set(beatJumpSize, forKey: Keys.beatJumpSize) } }
    @Published var renameAfter: Bool { didSet { defaults.set(renameAfter, forKey: Keys.renameAfter) } }

    func stepBeatJump(by steps: Int) {
        let sizes = Self.beatJumpSizes
        let index = sizes.firstIndex { $0 >= beatJumpSize } ?? sizes.count - 1
        beatJumpSize = sizes[min(sizes.count - 1, max(0, index + steps))]
    }

    static let jogAdjustMiddle: Float = 0.5
    @Published var jogAdjust: Float { didSet { defaults.set(jogAdjust, forKey: Keys.jogAdjust) } }
    @Published var waveformRate: WaveformRate {
        didSet { defaults.set(waveformRate.rawValue, forKey: Keys.waveformRate) }
    }
    @Published var appearance: Appearance {
        didSet {
            defaults.set(appearance.rawValue, forKey: Keys.appearance)
            applyAppearance()
        }
    }

    func applyAppearance() {
        NSApp?.appearance = appearance.appKit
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
        static let offerRecordingTrim = "modulr.offerRecordingTrim"
        static let deckScreenTouch = "modulr.deckScreenTouch"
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
        static let deckScreenFirstSection = "modulr.deckScreenFirstSection"
        static let sectionOrder = "modulr.sectionOrder"
        static let crossfaderCurve = "modulr.crossfaderCurve"
        static let tempoRange = "modulr.tempoRange"
        static let masterTempo = "modulr.masterTempo"
        static let mixerListTextSize = "modulr.mixerListTextSize"
        static let appearance = "modulr.appearance"
        static let waveformRate = "modulr.waveformRate"
        static let quantize = "modulr.quantise"
        static let singleDeckZoom = "modulr.singleDeckZoom"
        static let mixerZoom = "modulr.mixerZoom"
        static let showPads = "modulr.showPads"
        static let showInspector = "modulr.showInspector"
        static let beatJumpSize = "modulr.beatJumpSize"
        static let renameAfter = "modulr.renameAfter"
        static let jogAdjust = "modulr.jogAdjust"
    }

    private init() {
        let d = UserDefaults.standard
        rekordboxEnabled = d.object(forKey: Keys.rekordbox) as? Bool ?? RekordboxApp.isInstalled
        sockseekEnabled = d.object(forKey: Keys.sockseek) as? Bool ?? (SockseekRunner.binaryPath != nil)
        showCues = d.object(forKey: Keys.showCues) as? Bool ?? true
        showGrid = d.object(forKey: Keys.showGrid) as? Bool ?? true
        playOnLoad = d.bool(forKey: Keys.playOnLoad)
        keepCuePoints = d.object(forKey: Keys.keepCuePoints) as? Bool ?? true
        hotCuesPlay = d.object(forKey: Keys.hotCuesPlay) as? Bool ?? true
        memoryCuesWhilePlaying = d.bool(forKey: Keys.memoryCuesWhilePlaying)
        headphoneCue = d.object(forKey: Keys.headphoneCue) as? Bool ?? true
        offerRecordingTrim = d.object(forKey: Keys.offerRecordingTrim) as? Bool ?? true
        deckScreenTouch = d.object(forKey: Keys.deckScreenTouch) as? Bool ?? true
        secondOutput = d.string(forKey: Keys.secondOutput) ?? ""
        mixerMode = d.bool(forKey: Keys.mixerMode)
        deckScreenLayout = d.string(forKey: Keys.deckScreenLayout).flatMap(DeckScreenLayout.init) ?? .oneScreen
        deckScreenDisplay = d.string(forKey: Keys.deckScreenDisplay) ?? ""
        recordingsFolder = d.string(forKey: Keys.recordingsFolder) ?? ""
        deckScreenSecondDisplay = d.string(forKey: Keys.deckScreenSecondDisplay) ?? ""
        decksAfterLoad = d.object(forKey: Keys.decksAfterLoad) as? Bool ?? true
        deckScreenKeepsAwake = d.object(forKey: Keys.deckScreenKeepsAwake) as? Bool ?? true
        blockNotifications = d.bool(forKey: Keys.blockNotifications)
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
        showInspector = d.bool(forKey: Keys.showInspector)
        beatJumpSize = d.object(forKey: Keys.beatJumpSize) as? Double ?? 32
        renameAfter = d.object(forKey: Keys.renameAfter) as? Bool ?? true
        jogAdjust = (d.object(forKey: Keys.jogAdjust) as? NSNumber)?.floatValue ?? Self.jogAdjustMiddle
        mixerListTextSize = d.string(forKey: Keys.mixerListTextSize).flatMap(ListTextSize.init) ?? .large
        appearance = d.string(forKey: Keys.appearance).flatMap(Appearance.init) ?? .dark
        waveformRate = d.string(forKey: Keys.waveformRate).flatMap(WaveformRate.init) ?? .sixty
        analysisSource = d.string(forKey: Keys.analysisSource).flatMap(AnalysisSource.init) ?? .modulr
    }

    static var pythonEnvironment: [String: String] {
        var env = NamingSettings.environment
        env["MODULR_ANALYSIS_SOURCE"] = UserDefaults.standard.string(forKey: Keys.analysisSource) ?? AnalysisSource.modulr.rawValue
        return env
    }
}
