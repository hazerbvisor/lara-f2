//
//  DynamicIslandView.swift
//  lara
//
//  Horizontal, iPad-fitting Dynamic Island via MobileGestalt + RemoteCall.
//

import SwiftUI
import UIKit
import Combine

private struct IslandPreset: Identifiable {
    let id: String
    let width: Double
    let height: Double
    let topInset: Double
}

struct DynamicIslandView: View {
    @ObservedObject var mgr: laramgr

    @AppStorage("didWidth") private var width: Double = 520
    @AppStorage("didHeight") private var height: Double = 44
    @AppStorage("didTopInset") private var topInset: Double = 12

    @State private var manualRunning = false
    @State private var autoRunning = false
    @State private var autoReapply = false
    @State private var applied = false
    @State private var status = ""
    @State private var capabilityEnabled: Bool? = nil
    @State private var capabilityBusy = false
    @Environment(\.scenePhase) private var scenePhase

    private static let reapplyTimer = Timer.publish(every: 3.0, on: .main, in: .common).autoconnect()

    private let presets: [IslandPreset] = [
        IslandPreset(id: "Compact", width: 320, height: 36, topInset: 10),
        IslandPreset(id: "Wide", width: 520, height: 44, topInset: 12),
        IslandPreset(id: "iPad Bar", width: 760, height: 48, topInset: 12),
    ]

    private var rcReady: Bool {
        mgr.rcready && mgr.sbProc != nil
    }

    private var rcStatusText: String {
        if rcReady {
            return L("Ready")
        }
        if mgr.rcrunning {
            return L("Initializing...")
        }
        if !mgr.dsready {
            return L("Initialize system first")
        }
        return L("Not initialized")
    }

    private var capabilityStatusText: String {
        guard let capabilityEnabled else {
            return L("Unknown")
        }
        return L(capabilityEnabled ? "Enabled" : "Disabled")
    }

    var body: some View {
        List {
            Section {
                Text("This tweak is designed for iPad. It enables the Dynamic Island capability in MobileGestalt, then resizes SpringBoard's SystemAperture views into a horizontal island via RemoteCall. Layout changes are temporary and are reset by a respring or SpringBoard relayout.")
            } header: {
                HeaderLabel(text: "Dynamic Island (iPad)", icon: "ipad")
            }

            Section {
                HStack {
                    Text("Dynamic Island capability")
                    Spacer()
                    Text(capabilityStatusText)
                        .foregroundColor(capabilityEnabled == true ? Color.green : Color.secondary)
                }

                Button {
                    setCapability(capabilityEnabled != true)
                } label: {
                    Text(capabilityEnabled == true ? "Disable Dynamic Island Capability" : "Enable Dynamic Island Capability")
                }
                .disabled(capabilityBusy || !mgr.sbxready)
            } header: {
                HeaderLabel(text: "MobileGestalt Capability", icon: "checklist")
            } footer: {
                Text("Modifying MobileGestalt is risky. The capability change requires a respring; the island geometry is resized separately through RemoteCall.")
            }

            Section {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Width")
                        Spacer()
                        Text("\(Int(width)) pt")
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                    }
                    Slider(value: $width, in: 200...1400, step: 1)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Height")
                        Spacer()
                        Text("\(Int(height)) pt")
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                    }
                    Slider(value: $height, in: 20...120, step: 1)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Top inset")
                        Spacer()
                        Text("\(Int(topInset)) pt")
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                    }
                    Slider(value: $topInset, in: 0...120, step: 1)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(presets) { preset in
                            Button {
                                width = preset.width
                                height = preset.height
                                topInset = preset.topInset
                            } label: {
                                Text(L(preset.id))
                                    .font(.footnote)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                HeaderLabel(text: "Geometry", icon: "capsule")
            } footer: {
                Text("Width, height, and top inset are measured in points. Values are clamped to the active window size.")
            }

            Section {
                HStack {
                    Text("Status")
                    Spacer()
                    Text(rcStatusText)
                        .foregroundColor(rcReady ? Color.green : Color.secondary)
                }

                if !mgr.rcready {
                    Button {
                        initializeRemoteCall()
                    } label: {
                        Text("Initialize SpringBoard RemoteCall")
                    }
                    .disabled(mgr.rcrunning || mgr.sbProc != nil || !mgr.dsready)
                }

                Button {
                    applyIsland()
                } label: {
                    Text("Apply Island")
                }
                .disabled(!mgr.rcready || mgr.sbProc == nil || manualRunning || mgr.lifecycleTeardownInFlight)

                Button {
                    resetIsland()
                } label: {
                    Text("Reset Island")
                }
                .disabled(!mgr.rcready || mgr.sbProc == nil || manualRunning || mgr.lifecycleTeardownInFlight)

                Button {
                    probeIsland()
                } label: {
                    Text("Probe Aperture Views")
                }
                .disabled(!mgr.rcready || mgr.sbProc == nil || manualRunning || mgr.lifecycleTeardownInFlight)

                Toggle("Auto reapply", isOn: $autoReapply)
                    .disabled(!mgr.rcready || mgr.sbProc == nil || manualRunning || mgr.lifecycleTeardownInFlight)

                if manualRunning {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text(status.isEmpty ? L("Working...") : status)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                } else if !status.isEmpty {
                    Text(status)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            } header: {
                HeaderLabel(text: "SpringBoard RemoteCall", icon: "terminal")
            } footer: {
                Text("Requires an initialized SpringBoard RemoteCall session. Auto reapply periodically re-applies the current geometry while this screen is open and active.")
            }
        }
        .navigationTitle(Text("Dynamic Island (iPad)"))
        .onAppear {
            width = min(max(width, 200), 1400)
            height = min(max(height, 20), 120)
            topInset = min(max(topInset, 0), 120)
            loadCapabilityState()
        }
        .onDisappear {
            autoReapply = false
        }
        .onChange(of: mgr.sbxready) { ready in
            if ready {
                loadCapabilityState()
            }
        }
        .onReceive(Self.reapplyTimer) { _ in
            autoReapplyIfNeeded()
        }
    }

    private func loadCapabilityState() {
        do {
            let dict = try loadMutablePlistDictionary(from: URL(fileURLWithPath: mgCurrentPath))
            if let cacheExtra = dict["CacheExtra"] as? NSDictionary,
               let value = cacheExtra["YlEtTtHlNesRBMal1CqRaA"] as? NSNumber {
                capabilityEnabled = value.intValue != 0
            } else {
                capabilityEnabled = false
            }
        } catch {
            capabilityEnabled = nil
            mgr.logmsg("(island) failed to read MobileGestalt capability: \(error)")
        }
    }

    private func setCapability(_ enable: Bool) {
        guard !capabilityBusy, mgr.sbxready else { return }
        capabilityBusy = true
        do {
            let dict = try loadMutablePlistDictionary(from: URL(fileURLWithPath: mgCurrentPath))
            guard let cacheExtra = dict["CacheExtra"] as? NSMutableDictionary else {
                throw "MobileGestalt CacheExtra is missing."
            }
            if enable {
                cacheExtra["YlEtTtHlNesRBMal1CqRaA"] = 1
            } else {
                cacheExtra.removeObject(forKey: "YlEtTtHlNesRBMal1CqRaA")
            }
            let mgData = try verifyPlist(dict, targetPath: mgCurrentPath)
            let result = mgr.lara_overwritefile(target: mgCurrentPath, data: mgData, fallback_vfs: false)
            capabilityBusy = false
            if result.ok {
                capabilityEnabled = enable
                Alertinator.shared.alert(
                    title: enable ? "Dynamic Island capability enabled" : "Dynamic Island capability disabled",
                    body: "Respring to apply the capability change. After respringing, reopen lara and initialize RemoteCall to resize the island.",
                    actionLabel: "Respring",
                    action: { mgr.respring() }
                )
            } else {
                throw "Overwrite failed: \(result.message)"
            }
        } catch {
            capabilityBusy = false
            Alertinator.shared.alert(title: "Failed to update MobileGestalt!", body: "\(error)")
        }
    }

    private func initializeRemoteCall() {
        guard mgr.dsready, !mgr.rcready, !mgr.rcrunning, mgr.sbProc == nil else { return }
        status = L("Initializing SpringBoard RemoteCall...")
        mgr.rcinit(process: "SpringBoard", migbypass: false) { success in
            if success {
                self.status = L("SpringBoard RemoteCall ready")
            } else {
                self.status = L("SpringBoard RemoteCall initialization failed")
            }
        }
    }

    private func applyIsland() {
        guard mgr.rcready, let proc = mgr.sbProc,
              !manualRunning, !mgr.lifecycleTeardownInFlight else { return }
        let w = width
        let h = height
        let y = topInset
        manualRunning = true
        status = L("Running Apply Island...")
        mgr.logmsg("(rc.island) apply \(Int(w))x\(Int(h)) y=\(Int(y))...")
        mgr.enqueueRemoteCallWork {
            let matched = Int(ipad_dynamic_island_apply(proc, w, h, y))
            DispatchQueue.main.async {
                self.manualRunning = false
                if matched > 0 {
                    self.applied = true
                    self.status = LF("Applied to %d view(s)", matched)
                } else if matched == 0 {
                    self.applied = false
                    self.status = L("No SystemAperture views found. Probe and check the logs.")
                } else {
                    self.applied = false
                    self.autoReapply = false
                    self.status = LF("Apply failed (%d)", matched)
                }
                self.mgr.logmsg("(rc.island) apply -> \(matched) view(s)")
            }
        }
    }

    private func resetIsland() {
        guard mgr.rcready, let proc = mgr.sbProc,
              !manualRunning, !mgr.lifecycleTeardownInFlight else { return }
        manualRunning = true
        status = L("Running Reset Island...")
        mgr.logmsg("(rc.island) reset...")
        mgr.enqueueRemoteCallWork {
            let restored = Int(ipad_dynamic_island_reset(proc))
            DispatchQueue.main.async {
                self.manualRunning = false
                self.applied = false
                if restored >= 0 {
                    self.status = LF("Restored %d view(s)", restored)
                } else {
                    self.autoReapply = false
                    self.status = LF("Reset failed (%d)", restored)
                }
                self.mgr.logmsg("(rc.island) reset -> \(restored) view(s)")
            }
        }
    }

    private func probeIsland() {
        guard mgr.rcready, let proc = mgr.sbProc,
              !manualRunning, !mgr.lifecycleTeardownInFlight else { return }
        manualRunning = true
        status = L("Running Probe Aperture Views...")
        mgr.logmsg("(rc.island) probe...")
        mgr.enqueueRemoteCallWork {
            let count = Int(ipad_dynamic_island_probe(proc))
            DispatchQueue.main.async {
                self.manualRunning = false
                if count > 0 {
                    self.status = LF("Found %d aperture view(s)", count)
                } else if count == 0 {
                    self.status = L("No SystemAperture views found. Check the logs.")
                } else {
                    self.status = LF("Probe failed (%d)", count)
                }
                self.mgr.logmsg("(rc.island) probe -> \(count) view(s)")
            }
        }
    }

    private func autoReapplyIfNeeded() {
        guard autoReapply, applied, scenePhase == .active,
              mgr.rcready, let proc = mgr.sbProc,
              !manualRunning, !autoRunning, !mgr.lifecycleTeardownInFlight else { return }
        let w = width
        let h = height
        let y = topInset
        autoRunning = true
        mgr.enqueueRemoteCallWork {
            let matched = Int(ipad_dynamic_island_reapply(proc, w, h, y))
            DispatchQueue.main.async {
                self.autoRunning = false
                if matched < 0 {
                    self.autoReapply = false
                    if !self.manualRunning {
                        self.status = LF("Auto reapply stopped (%d)", matched)
                    }
                    self.mgr.logmsg("(rc.island) reapply failed (\(matched)); auto reapply stopped")
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        DynamicIslandView(mgr: laramgr.shared)
    }
}
