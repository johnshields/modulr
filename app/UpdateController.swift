import Combine
import SwiftUI
import Sparkle

@MainActor
final class UpdateController: NSObject, ObservableObject, SPUUpdaterDelegate, @preconcurrency SPUStandardUserDriverDelegate {
    @Published private(set) var canCheck = false
    @Published private(set) var availableVersion: String?
    @Published private(set) var installedVersion: String?
    private static let lastVersionKey = "modulr.lastVersion"
    private let mixer = MixEngine.shared
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: self, userDriverDelegate: self
    )

    override init() {
        super.init()
        let updater = controller.updater
        if updater.automaticallyChecksForUpdates && updater.canCheckForUpdates {
            updater.checkForUpdatesInBackground()
        }

        Publishers.CombineLatest4(
            updater.publisher(for: \.canCheckForUpdates),
            mixer.deck(.a).$isPlaying,
            mixer.deck(.b).$isPlaying,
            mixer.recorder.$startedAt
        )
        .map { ready, a, b, recording in ready && !a && !b && recording == nil }
        .removeDuplicates()
        .assign(to: &$canCheck)
        noteInstalledVersion()
    }

    func dismissInstalled() {
        installedVersion = nil
    }

    private func noteInstalledVersion() {
        guard let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else { return }
        let defaults = UserDefaults.standard
        let updated = defaults.string(forKey: Self.lastVersionKey).map {
            SUStandardVersionComparator.default.compareVersion($0, toVersion: current) == .orderedAscending
        } ?? Database.shared.existedAtLaunch
        if updated { installedVersion = current }
        defaults.set(current, forKey: Self.lastVersionKey)
    }

    func check() {
        guard canCheck, !busy else { return }
        dismiss()
        controller.checkForUpdates(nil)
    }

    func dismiss() {
        availableVersion = nil
    }

    private var busy: Bool {
        mixer.recorder.isRecording || Deck.allCases.contains { mixer.deck($0).isPlaying }
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem,
                                                              andInImmediateFocus immediateFocus: Bool) -> Bool {
        false
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem,
                                                   state: SPUUserUpdateState) {
        if !handleShowingUpdate { availableVersion = update.displayVersionString }
    }

    func standardUserDriverWillFinishUpdateSession() {
        dismiss()
    }

    func updaterShouldRelaunchApplication(_ updater: SPUUpdater) -> Bool {
        !busy
    }
}

struct UpdateNotice: View {
    let version: String
    let notes: URL
    let dismiss: () -> Void
    let update: () -> Void

    var body: some View {
        NoticeCard(title: "Update Available", dismissHelp: "Dismiss update", dismiss: dismiss) {
            Text("Modulr v\(version) is ready.").foregroundStyle(.secondary)
            Text("Modulr will restart to finish the update.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Link("Release notes", destination: notes).underline()
            AppButton(title: "Update", kind: .primary, fullWidth: true, action: update)
        }
    }
}

struct UpdatedNotice: View {
    let version: String
    let notes: URL
    let dismiss: () -> Void

    var body: some View {
        NoticeCard(title: "Modulr Updated", dismissHelp: "Dismiss", dismiss: dismiss) {
            Text("You’re now on v\(version).").foregroundStyle(.secondary)
            Link("Release notes", destination: notes).underline()
        }
    }
}

private struct NoticeCard<Content: View>: View {
    let title: String
    let dismissHelp: String
    let dismiss: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Button("Close", systemImage: "xmark", action: dismiss)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .help(dismissHelp)
            }
            content
        }
        .padding(16)
        .frame(width: 340)
        .background(.black, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.separator))
        .shadow(color: .black.opacity(0.16), radius: 12, y: 4)
        .padding(16)
        .environment(\.colorScheme, .dark)
    }
}
