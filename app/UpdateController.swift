import Combine
import SwiftUI
import Sparkle

@MainActor
final class UpdateController: NSObject, ObservableObject, SPUUpdaterDelegate, @preconcurrency SPUStandardUserDriverDelegate {
    @Published private(set) var canCheck = false
    @Published private(set) var availableVersion: String?
    private let mixer = MixEngine.shared
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: self, userDriverDelegate: self
    )

    override init() {
        super.init()
        Publishers.CombineLatest4(
            controller.updater.publisher(for: \.canCheckForUpdates),
            mixer.deck(.a).$isPlaying,
            mixer.deck(.b).$isPlaying,
            mixer.recorder.$startedAt
        )
        .map { ready, a, b, recording in ready && !a && !b && recording == nil }
        .removeDuplicates()
        .assign(to: &$canCheck)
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
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Update Available").font(.headline)
                Spacer()
                Button("Close", systemImage: "xmark", action: dismiss)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .help("Dismiss update")
            }
            Text("Modulr v\(version) is ready.").foregroundStyle(.secondary)
            Text("Modulr will restart to finish the update.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Link("Release notes", destination: notes).underline()
            AppButton(title: "Update", kind: .primary, fullWidth: true, action: update)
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
