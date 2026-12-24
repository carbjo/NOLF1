// SetupView.swift -- the first screen: is the game there, get it here, play.

import SwiftUI
import UniformTypeIdentifiers

struct SetupView: View {
    let play: (GameInstall) -> Void

    @StateObject private var importer = DiscImporter()
    @State private var install: GameInstall?
    @State private var picking = false
    @State private var showSettings = false
    @State private var problem: String?
    /// The picked files stay readable until the import has let go of them.
    @State private var held: [URL] = []

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Text("No One Lives Forever").font(.largeTitle.bold())
            status
            HStack(spacing: 14) {
                if importer.working {
                    Button("Cancel", role: .cancel) { importer.cancel() }.buttonStyle(.bordered)
                } else {
                    if let i = install, i.usable {
                        Button { play(i) } label: { Label("Play", systemImage: "play.fill").padding(.horizontal, 12) }
                            .buttonStyle(.borderedProminent).accessibilityIdentifier("play")
                    }
                    Button { picking = true } label: { Label(install?.usable == true ? "Import Again…" : "Import Game…", systemImage: "square.and.arrow.down") }
                        .buttonStyle(.bordered)
                    Button { showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
                        .buttonStyle(.bordered)
                }
            }
            .controlSize(.large)
            Spacer()
            if install?.usable != true {
                Text("Choose an image (ISO) of the Mac game disc, or a folder with an installed Game of the Year edition. You can also copy that folder into “NOLF” in the Files app.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 560)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tint(.orange)
        .onAppear(perform: rescan)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in rescan() }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder, .item], allowsMultipleSelection: true) { r in
            switch r {
            case .success(let urls): start(urls)
            case .failure(let e): problem = e.localizedDescription
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
    }

    @ViewBuilder private var status: some View {
        switch importer.state {
        case .working(let text, let part):
            ProgressView(value: part) { Text(text) }.frame(maxWidth: 420)
        case .needsOtherDisc(let text), .failed(let text):
            message(text)
        case .idle:
            if let problem { message(problem) }
            else if let i = install, !i.usable { message(i.problems.joined(separator: "\n")) }
            else if install == nil { message("The game’s data is not on this device yet.") }
            else { message("Ready.") }
        }
    }
    private func message(_ s: String) -> some View {
        Text(s).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 560)
    }

    private func start(_ urls: [URL]) {
        release()
        problem = nil
        held = urls.filter { $0.startAccessingSecurityScopedResource() }
        importer.add(urls) { folder in
            // A gigabyte the player has on a disc need not be in the backup.
            var u = folder, v = URLResourceValues()
            v.isExcludedFromBackup = true
            try? u.setResourceValues(v)
            release()
            rescan()
        }
    }
    private func release() { held.forEach { $0.stopAccessingSecurityScopedResource() }; held = [] }

    private func rescan() {
        guard !importer.working else { return }
        let found = Paths.candidates.map { GameInstall.scan($0) }
        // An incomplete one is worth its explanation; an empty folder is not.
        install = found.first(where: \.usable) ?? found.first { !$0.dirs.isEmpty }
    }
}

struct SettingsView: View {
    @State private var s = GameSettings.current
    @State private var confirmReset = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Look sensitivity") {
                        Slider(value: $s.lookSensitivity, in: 0.3...3).frame(maxWidth: 260)
                    }
                    Toggle("Two-finger steering", isOn: $s.twoFingerSteering)
                    Toggle("Tap the screen to fire", isOn: $s.tapToFire)
                    Toggle("Button haptics", isOn: $s.haptics)
                    Toggle("Show hints", isOn: $s.showHints)
                    if GameRunner.started {
                        Button("Edit Buttons…") {
                            dismiss()
                            LocalNotification.send(.layoutEditingRequested)
                        }
                    }
                    Button("Reset Button Layouts…", role: .destructive) { confirmReset = true }
                        .confirmationDialog("Replace all button layouts with the original ones?", isPresented: $confirmReset, titleVisibility: .visible) {
                            Button("Reset Layouts", role: .destructive) { GamepadManager.shared.reset() }
                        }
                } header: { Text("Controls") } footer: {
                    Text("Two-finger steering: while one finger looks around, a second finger on the free part of the screen fires for as long as it is down. In menus the first finger moves the pointer from a distance and the second one clicks; swipe quickly with the second to change the distance. A tap with one finger still clicks where it lands.")
                }
                Section {
                    Picker("Text and HUD size", selection: $s.interfaceLines) {
                        Text("Large").tag(480); Text("Medium").tag(600); Text("Small").tag(768)
                    }
                    Toggle("120 Hz display", isOn: $s.highFrameRate)
                } header: { Text("Display") } footer: { Text("Display settings apply the next time the game starts.") }
            }
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .onChange(of: s) { GameSettings.current = $0 }
    }
}
