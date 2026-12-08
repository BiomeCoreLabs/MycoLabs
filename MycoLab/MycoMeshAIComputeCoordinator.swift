//
//  MycoMeshAIComputeCoordinator.swift
//  MycoLab
//
//  Distributed Swarm AI Architecture for MycoLab:
//  - Raspberry Pi 3B (1GB RAM) acts as the 24/7 Mainframe Coordinator, rule-engine safety anchor,
//    and chamber experience data logger
//  - Dedicated Camera iPhone (always plugged in) provides idle Apple Neural Engine compute
//    while strictly protecting livestream & camera capture via thermal throttling and low priority
//  - Personal Monitoring iPhone defaults to controller/viewer mode to preserve battery
//    (user can opt-in/out anytime via the per-device compute toggle)
//  - Galaxy S6 (WallPanel Pro) appears as a lightweight Cleanroom Kiosk viewer node
//  - Supports Phase 1 (Co-Pilot: Rule engine protects, AI learns & predicts)
//  - Prepares Phase 2 (Autonomous AI: Custom Mesh LLM takes over once proven)
//

import Foundation
import SwiftUI
import Combine
#if canImport(UIKit)
import UIKit
#endif

// MARK: - 1. MESH NODE CAPABILITY MODEL
public struct MycoMeshNodeProfile: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var deviceName: String
    public var platformType: String // "Pi", "iPhone", "iPad", "Android", "MacBook"
    public var ipAddress: String
    public var cpuCores: Int
    public var ramMb: Int
    public var hasNeuralEngine: Bool
    public var neuralEngineCores: Int
    public var isCharging: Bool
    public var isOnline: Bool
    public var lastSeen: Date
    public var assignedRole: String
    public var isCoordinator: Bool
    public var isComputeContributor: Bool
    public var isDedicatedCamera: Bool = false
    public var thermalState: String = "nominal"

    public var iconName: String {
        switch platformType.lowercased() {
        case "pi", "raspberrypi", "raspberry pi":
            return "cpu.fill"
        case "android", "kiosk", "wallpanel":
            return "rectangle.inset.filled"
        case "macbook", "mac":
            return "laptopcomputer"
        case "ipad":
            return "ipad"
        default:
            return isDedicatedCamera ? "video.fill" : "iphone"
        }
    }

    public var badgeColor: Color {
        if isCoordinator {
            return Color.red
        }
        if platformType.lowercased() == "android" {
            return Color.teal
        }
        if !isComputeContributor {
            return Color.gray
        }
        if thermalState == "serious" || thermalState == "critical" {
            return Color.orange
        }
        switch platformType.lowercased() {
        case "macbook", "mac":
            return Color.blue
        case "ipad":
            return Color.purple
        default:
            return isDedicatedCamera ? Color.purple : Color.green
        }
    }
}

// MARK: - 2. CHAMBER PHYSICS & CO-PILOT MODELS
public struct MycoMeshChamberStats: Codable, Equatable, Sendable {
    public var totalExperiences: Int = 0
    public var humidifierSamples: Int = 0
    public var avgHumidifierDeltaPct: Double? = nil
    public var faeSamples: Int = 0
    public var avgFaeDeltaPct: Double? = nil
    public var avgTempC: Double? = nil
    public var avgHumidityPct: Double? = nil

    enum CodingKeys: String, CodingKey {
        case totalExperiences = "total_experiences"
        case humidifierSamples = "humidifier_samples"
        case avgHumidifierDeltaPct = "avg_humidifier_delta_pct"
        case faeSamples = "fae_samples"
        case avgFaeDeltaPct = "avg_fae_delta_pct"
        case avgTempC = "avg_temp_c"
        case avgHumidityPct = "avg_humidity_pct"
    }
}

public struct MycoAICoPilotInsight: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID = UUID()
    public var timestamp: Date = Date()
    public var title: String
    public var aiPrediction: String
    public var ruleEngineAction: String
    public var agreementScorePct: Int // 0 - 100%
    public var executedByNode: String
}

// MARK: - Wire DTOs for Pi Server (/api/mesh/*)
private struct PiMeshNodeDTO: Codable {
    let id: String
    let device_name: String
    let platform_type: String
    let ip_address: String
    let cpu_cores: Int
    let ram_mb: Int
    let has_neural_engine: Bool
    let neural_engine_cores: Int
    let is_charging: Bool
    let is_online: Bool
    let last_seen: Double
    let assigned_role: String
    let is_coordinator: Bool
    let is_compute_contributor: Bool
    let is_dedicated_camera: Bool?
    let thermal_state: String?

    func toModel() -> MycoMeshNodeProfile {
        MycoMeshNodeProfile(
            id: id,
            deviceName: device_name,
            platformType: platform_type,
            ipAddress: ip_address,
            cpuCores: cpu_cores,
            ramMb: ram_mb,
            hasNeuralEngine: has_neural_engine,
            neuralEngineCores: neural_engine_cores,
            isCharging: is_charging,
            isOnline: is_online,
            lastSeen: Date(timeIntervalSince1970: last_seen),
            assignedRole: assigned_role,
            isCoordinator: is_coordinator,
            isComputeContributor: is_compute_contributor,
            isDedicatedCamera: is_dedicated_camera ?? false,
            thermalState: thermal_state ?? "nominal"
        )
    }
}

private struct PiMeshInsightDTO: Codable {
    let id: String?
    let timestamp: Double?
    let title: String?
    let ai_prediction: String?
    let rule_engine_action: String?
    let agreement_score_pct: Int?
    let executed_by_node: String?

    func toModel() -> MycoAICoPilotInsight {
        MycoAICoPilotInsight(
            id: UUID(),
            timestamp: timestamp.map { Date(timeIntervalSince1970: $0) } ?? Date(),
            title: title ?? "Co-Pilot Analyse",
            aiPrediction: ai_prediction ?? "",
            ruleEngineAction: rule_engine_action ?? "",
            agreementScorePct: agreement_score_pct ?? 90,
            executedByNode: executed_by_node ?? "Pi 3B Coordinator"
        )
    }
}

private struct PiMeshNodesResponseDTO: Codable {
    let success: Bool
    let nodes: [PiMeshNodeDTO]?
    let stats: MycoMeshChamberStats?
    let insights: [PiMeshInsightDTO]?
}

// MARK: - 3. COORDINATOR ENGINE
@MainActor
public final class MycoMeshAIComputeCoordinator: ObservableObject {
    public static let shared = MycoMeshAIComputeCoordinator()

    // Cluster State
    @Published public var nodes: [MycoMeshNodeProfile] = []
    @Published public var coPilotInsights: [MycoAICoPilotInsight] = []
    @Published public var chamberStats: MycoMeshChamberStats = MycoMeshChamberStats()
    @Published public var isScanningMesh: Bool = false
    @Published public var isPiMeshConnected: Bool = false
    @Published public var connectedPiHost: String? = nil
    @Published public var lastMeshHeartbeat: Date? = nil

    // Compute Contribution Toggle for THIS Device
    /// Dedicated Camera iPhone defaults to ON (plugged in at tent); personal monitoring phone defaults to OFF.
    @Published public var isLocalComputeContributionEnabled: Bool = false {
        didSet {
            UserDefaults.standard.set(isLocalComputeContributionEnabled, forKey: "mycolab_mesh_compute_contribution")
            updateLocalNodeProfile()
            Task { await syncMeshWithPiCoordinator() }
        }
    }

    /// In Co-Pilot mode (Phase 1), the deterministic rule engine maintains physical control.
    @Published public var isCoPilotActive: Bool = true {
        didSet {
            UserDefaults.standard.set(isCoPilotActive, forKey: "mycolab_ai_copilot_active")
        }
    }

    /// In Autonomous Supreme mode (Phase 2 - Future), the Custom Mesh LLM takes over.
    @Published public var isAutonomousAISupremeActive: Bool = false {
        didSet {
            UserDefaults.standard.set(isAutonomousAISupremeActive, forKey: "mycolab_ai_autonomous_supreme")
        }
    }

    // UI Modal Triggers
    @Published public var showClusterHUD: Bool = false

    private var heartbeatTask: Task<Void, Never>? = nil
    private var preferredHostsOverride: [String] = []
    private var preferredPortOverride: Int = 8088

    private var isDedicatedCameraDevice: Bool {
        UserDefaults.standard.bool(forKey: "mycolab_is_dedicated_camera_device")
    }

    public var currentThermalStateLabel: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "nominal"
        case .fair: return "fair"
        case .serious: return "serious"
        case .critical: return "critical"
        @unknown default: return "nominal"
        }
    }

    /// Automatic safety guard: pauses Edge AI compute if phone becomes warm so livestreaming is never impacted.
    public var isThermallyThrottled: Bool {
        let s = ProcessInfo.processInfo.thermalState
        return s == .serious || s == .critical
    }

    private var stableNodeID: String {
        let key = "mycolab_mesh_node_id"
        if let existing = UserDefaults.standard.string(forKey: key), !existing.isEmpty {
            return existing
        }
        let platform = MycoDevicePlatform.isMac ? "mac" : (MycoDevicePlatform.isPad ? "ipad" : "iphone")
        let created = "\(platform)-\(UUID().uuidString.prefix(8).lowercased())"
        UserDefaults.standard.set(created, forKey: key)
        return created
    }

    private init() {
        let isDedicatedCam = UserDefaults.standard.bool(forKey: "mycolab_is_dedicated_camera_device")
        if UserDefaults.standard.object(forKey: "mycolab_mesh_compute_contribution") != nil {
            self.isLocalComputeContributionEnabled = UserDefaults.standard.bool(forKey: "mycolab_mesh_compute_contribution")
        } else {
            // Smart default: dedicated tent camera phone contributes idle compute; personal phone saves battery.
            self.isLocalComputeContributionEnabled = isDedicatedCam
        }

        if UserDefaults.standard.object(forKey: "mycolab_ai_copilot_active") != nil {
            self.isCoPilotActive = UserDefaults.standard.bool(forKey: "mycolab_ai_copilot_active")
        }
        if UserDefaults.standard.object(forKey: "mycolab_ai_autonomous_supreme") != nil {
            self.isAutonomousAISupremeActive = UserDefaults.standard.bool(forKey: "mycolab_ai_autonomous_supreme")
        }

        setupLocalNode()
        startPeriodicMeshDiscovery()
        seedInitialInsights()
    }

    // MARK: - Local Node Profile Generation
    public func createLocalNodeProfile() -> MycoMeshNodeProfile {
        let process = ProcessInfo.processInfo
        let cores = process.activeProcessorCount
        let ramMb = Int(process.physicalMemory / (1024 * 1024))
        let isDedicatedCam = isDedicatedCameraDevice
        let effectiveContrib = isLocalComputeContributionEnabled && !isThermallyThrottled

        let isMac = MycoDevicePlatform.isMac
        let isPad = MycoDevicePlatform.isPad

        let name: String
        let platform: String
        let neuralCores: Int

        if isDedicatedCam {
            name = "Kweekruimte Camera iPhone"
            platform = "iPhone"
            neuralCores = 16
        } else if isMac {
            name = "Mac Werkstation"
            platform = "MacBook"
            neuralCores = 16
        } else if isPad {
            name = "iPad Lab Terminal"
            platform = "iPad"
            neuralCores = 16
        } else {
            name = "Persoonlijke iPhone"
            platform = "iPhone"
            neuralCores = 16
        }

        var isCharging = false
        #if canImport(UIKit) && !targetEnvironment(macCatalyst)
        if !UIDevice.current.isBatteryMonitoringEnabled {
            UIDevice.current.isBatteryMonitoringEnabled = true
        }
        isCharging = (UIDevice.current.batteryState == .charging || UIDevice.current.batteryState == .full)
        #endif

        let role: String
        if isThermallyThrottled && isLocalComputeContributionEnabled {
            role = "Thermisch Gepauzeerd (Livestream Beschermd)"
        } else if isDedicatedCam && effectiveContrib {
            role = "Kweekcam + Edge AI Node (Vrije Rekenkracht)"
        } else if isDedicatedCam {
            role = "Alleen Kweekcam (AI Uitgeschakeld)"
        } else if effectiveContrib {
            role = "Edge AI Node + Monitor"
        } else {
            role = "Alleen Monitor / Controller (Batterij Sparen)"
        }

        return MycoMeshNodeProfile(
            id: stableNodeID,
            deviceName: name,
            platformType: platform,
            ipAddress: "LAN / Tailscale",
            cpuCores: effectiveContrib ? cores : 0,
            ramMb: effectiveContrib ? ramMb : 0,
            hasNeuralEngine: effectiveContrib,
            neuralEngineCores: effectiveContrib ? neuralCores : 0,
            isCharging: isCharging,
            isOnline: true,
            lastSeen: Date(),
            assignedRole: role,
            isCoordinator: false,
            isComputeContributor: effectiveContrib,
            isDedicatedCamera: isDedicatedCam,
            thermalState: currentThermalStateLabel
        )
    }

    public func updateLocalNodeProfile() {
        let updated = createLocalNodeProfile()
        if let idx = nodes.firstIndex(where: { $0.id == updated.id }) {
            nodes[idx] = updated
        } else if let idx = nodes.firstIndex(where: { !$0.isCoordinator && $0.platformType.lowercased() != "android" }) {
            nodes[idx] = updated
        }
    }

    private func setupLocalNode() {
        let local = createLocalNodeProfile()

        let piNode = MycoMeshNodeProfile(
            id: "pi3b-hub-coordinator",
            deviceName: "Raspberry Pi 3B Mainframe",
            platformType: "Pi",
            ipAddress: GrowEnvironmentConfig.defaultPiHubHost,
            cpuCores: 4,
            ramMb: 1024,
            hasNeuralEngine: false,
            neuralEngineCores: 0,
            isCharging: true,
            isOnline: false,
            lastSeen: Date(),
            assignedRole: "24/7 Coordinator, Regelsysteem & Tent-Geheugen",
            isCoordinator: true,
            isComputeContributor: true
        )

        self.nodes = [piNode, local]
    }

    // MARK: - Pooled Compute Aggregates
    public var totalPooledCores: Int {
        nodes.filter { $0.isOnline && $0.isComputeContributor }.reduce(0) { $0 + $1.cpuCores }
    }

    public var totalNeuralEngineCores: Int {
        nodes.filter { $0.isOnline && $0.isComputeContributor }.reduce(0) { $0 + $1.neuralEngineCores }
    }

    public var totalPooledRamGb: Double {
        let mb = nodes.filter { $0.isOnline && $0.isComputeContributor }.reduce(0) { $0 + $1.ramMb }
        return Double(mb) / 1024.0
    }

    public var onlineNodesCount: Int {
        nodes.filter { $0.isOnline }.count
    }

    public var activeComputeNodesCount: Int {
        nodes.filter { $0.isOnline && $0.isComputeContributor }.count
    }

    // MARK: - Cluster Discovery & Live Pi Sync
    public func startPeriodicMeshDiscovery() {
        heartbeatTask?.cancel()
        heartbeatTask = Task { [weak self] in
            // Initial quick sync after launch
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            while !Task.isCancelled {
                await self?.syncMeshWithPiCoordinator()
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
    }

    private func resolveCandidatePiHosts() -> [String] {
        var hosts: [String] = []
        for h in preferredHostsOverride {
            let clean = h.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty && !hosts.contains(clean) { hosts.append(clean) }
        }
        let keys = ["mycolab_last_successful_hub_ip", "mycolab_pi_hub_ip"]
        for key in keys {
            if let val = UserDefaults.standard.string(forKey: key)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !val.isEmpty, !hosts.contains(val) {
                hosts.append(val)
            }
        }
        let defaults = [GrowEnvironmentConfig.defaultPiHubHost, "pi-lab.local"]
        for host in defaults where !hosts.contains(host) {
            hosts.append(host)
        }
        return hosts
    }

    public func syncMeshWithPiCoordinator(preferredHosts: [String]? = nil, port: Int? = nil) async {
        if let preferredHosts, !preferredHosts.isEmpty {
            self.preferredHostsOverride = preferredHosts
        }
        if let port, port > 0 {
            self.preferredPortOverride = port
        }

        isScanningMesh = true
        defer { isScanningMesh = false }

        let local = createLocalNodeProfile()
        updateLocalNodeProfile()

        let payload: [String: Any] = [
            "id": local.id,
            "device_name": local.deviceName,
            "platform_type": local.platformType,
            "cpu_cores": local.cpuCores,
            "ram_mb": local.ramMb,
            "has_neural_engine": local.hasNeuralEngine,
            "neural_engine_cores": local.neuralEngineCores,
            "is_charging": local.isCharging,
            "assigned_role": local.assignedRole,
            "is_compute_contributor": local.isComputeContributor,
            "is_dedicated_camera": local.isDedicatedCamera,
            "thermal_state": local.thermalState
        ]

        guard let bodyData = try? JSONSerialization.data(withJSONObject: payload) else { return }

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3.0
        config.timeoutIntervalForResource = 4.0
        let session = URLSession(configuration: config)

        let targetPort = preferredPortOverride
        for host in resolveCandidatePiHosts() {
            guard let url = URL(string: "http://\(host):\(targetPort)/api/mesh/register") else { continue }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = bodyData

            do {
                let (data, response) = try await session.data(for: req)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    continue
                }

                let decoded = try JSONDecoder().decode(PiMeshNodesResponseDTO.self, from: data)
                if decoded.success {
                    if let remoteNodes = decoded.nodes {
                        self.nodes = remoteNodes.map { $0.toModel() }
                    }
                    if let stats = decoded.stats {
                        self.chamberStats = stats
                    }
                    if let remoteInsights = decoded.insights, !remoteInsights.isEmpty {
                        self.coPilotInsights = remoteInsights.map { $0.toModel() }
                    }
                    self.isPiMeshConnected = true
                    self.connectedPiHost = host
                    self.lastMeshHeartbeat = Date()
                    UserDefaults.standard.set(host, forKey: "mycolab_last_successful_hub_ip")
                    return
                }
            } catch {
                continue
            }
        }

        // Offline fallback: mark Pi offline, keep local node accurate
        self.isPiMeshConnected = false
        if let piIdx = self.nodes.firstIndex(where: { $0.isCoordinator }) {
            self.nodes[piIdx].isOnline = false
        }
        self.lastMeshHeartbeat = Date()
    }

    // MARK: - Co-Pilot Learning Log
    public func recordCoPilotInsight(
        title: String,
        prediction: String,
        ruleAction: String,
        agreement: Int,
        node: String
    ) {
        let item = MycoAICoPilotInsight(
            title: title,
            aiPrediction: prediction,
            ruleEngineAction: ruleAction,
            agreementScorePct: agreement,
            executedByNode: node
        )
        coPilotInsights.insert(item, at: 0)
        if coPilotInsights.count > 40 {
            coPilotInsights.removeLast()
        }
    }

    private func seedInitialInsights() {
        if coPilotInsights.isEmpty {
            coPilotInsights = [
                MycoAICoPilotInsight(
                    title: "Regelsysteem Actief (Fase 1 Co-Pilot)",
                    aiPrediction: "Kweekruimte-ervaringen worden op de Pi gelogd voor toekomstige Custom LLM training.",
                    ruleEngineAction: "Pi Autopilot bewaakt temperatuur, RV, mist-lockout en FAE-ventilatie 24/7.",
                    agreementScorePct: 100,
                    executedByNode: "Raspberry Pi 3B Mainframe"
                )
            ]
        }
    }
}

// MARK: - 4. MESH CLUSTER HUD SHEET VIEW
public struct MycoMeshClusterHUDView: View {
    @ObservedObject var coordinator = MycoMeshAIComputeCoordinator.shared
    @EnvironmentObject var store: MycoStore
    @Environment(\.dismiss) private var dismiss

    public init() {}

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    clusterOverviewBanner
                    deviceComputeContributionCard
                    pooledComputeCards
                    chamberLearningCard
                    architectureModeCard
                    swarmNodesSection
                    coPilotInsightsSection
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .scrollContentBackground(.hidden)
            .background(MycoTheme.bg.ignoresSafeArea())
            .navigationTitle(store.t(nl: "MycoMesh AI Cluster", en: "MycoMesh AI Cluster"))
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await coordinator.syncMeshWithPiCoordinator(
                    preferredHosts: store.candidatePiHubIPs,
                    port: store.db.environmentConfig.effectivePiHubPort
                )
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        Task {
                            await coordinator.syncMeshWithPiCoordinator(
                                preferredHosts: store.candidatePiHubIPs,
                                port: store.db.environmentConfig.effectivePiHubPort
                            )
                        }
                    } label: {
                        if coordinator.isScanningMesh {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(store.t(nl: "Gereed", en: "Done")) {
                        dismiss()
                    }
                    .bold()
                    .foregroundColor(MycoTheme.blue)
                }
            }
        }
    }

    // MARK: - Header Banner
    private var clusterOverviewBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color.purple.opacity(0.2))
                        .frame(width: 44, height: 44)
                    Image(systemName: "circle.grid.cross.fill")
                        .font(.title3)
                        .foregroundColor(Color.purple)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(store.t(nl: "Pi Mainframe & Edge Mesh", en: "Pi Mainframe & Edge Mesh"))
                            .font(.headline.bold())
                            .foregroundColor(.white)
                        Text("FASE 1")
                            .font(.system(size: 9, weight: .black))
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.purple)
                            .cornerRadius(4)
                    }
                    Text(store.t(
                        nl: "Pi 3B als hoofdframe + Camera-iPhone voor rekenkracht + Galaxy S6 Kiosk.",
                        en: "Pi 3B mainframe + Camera iPhone compute + Galaxy S6 Kiosk."
                    ))
                    .font(.caption)
                    .foregroundColor(MycoTheme.textSecondary)
                }
            }

            Divider().background(MycoTheme.border)

            HStack {
                HStack(spacing: 6) {
                    Image(systemName: coordinator.isPiMeshConnected ? "antenna.radiowaves.left.and.right" : "wifi.slash")
                        .foregroundColor(coordinator.isPiMeshConnected ? Color.green : Color.orange)
                    Text(
                        coordinator.isPiMeshConnected
                        ? "\(coordinator.activeComputeNodesCount) " + store.t(nl: "Reken-Nodes • Pi Live (\(coordinator.connectedPiHost ?? ""))", en: "Compute Nodes • Pi Live (\(coordinator.connectedPiHost ?? ""))")
                        : store.t(nl: "Pi Mesh Offline (Lokaal Overzicht)", en: "Pi Mesh Offline (Local View)")
                    )
                    .font(.caption.bold())
                    .foregroundColor(coordinator.isPiMeshConnected ? Color.green : Color.orange)
                }

                Spacer()

                if let hb = coordinator.lastMeshHeartbeat {
                    Text(hb.formatted(date: .omitted, time: .standard))
                        .font(.caption2.monospaced())
                        .foregroundColor(MycoTheme.textSecondary)
                }
            }
        }
        .padding(14)
        .background(MycoTheme.card)
        .cornerRadius(14)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.purple.opacity(0.35), lineWidth: 1)
        )
    }

    // MARK: - Device Compute Contribution Card
    private var deviceComputeContributionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $coordinator.isLocalComputeContributionEnabled) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Image(systemName: coordinator.isLocalComputeContributionEnabled ? "bolt.batteryblock.fill" : "battery.100")
                            .foregroundColor(coordinator.isLocalComputeContributionEnabled ? Color.green : Color.orange)
                        Text(store.t(
                            nl: "Gebruik dit toestel (\(MycoDevicePlatform.deviceName)) voor AI",
                            en: "Use this device (\(MycoDevicePlatform.deviceName)) for AI"
                        ))
                        .font(.subheadline.bold())
                        .foregroundColor(.white)
                    }

                    Text(store.t(
                        nl: coordinator.isLocalComputeContributionEnabled
                            ? (coordinator.isThermallyThrottled
                               ? "🌡️ Toestel is warm: AI tijdelijk gepauzeerd zodat livestream soepel blijft."
                               : "✅ Stelt vrije Neural Engine & CPU beschikbaar (lage prioriteit, livestream heeft voorrang).")
                            : "⏸️ Rekenkracht uitgeschakeld. Dit toestel spaart batterij en fungeert puur als monitor/controller.",
                        en: coordinator.isLocalComputeContributionEnabled
                            ? (coordinator.isThermallyThrottled
                               ? "🌡️ Device is warm: AI paused to protect livestream performance."
                               : "✅ Contributes idle Neural Engine & CPU (low priority, livestream always prioritized).")
                            : "⏸️ Compute disabled. Saves battery and acts purely as monitor/controller."
                    ))
                    .font(.caption2)
                    .foregroundColor(MycoTheme.textSecondary)
                }
            }
            .tint(Color.purple)
        }
        .padding(14)
        .background(MycoTheme.card)
        .cornerRadius(14)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(coordinator.isLocalComputeContributionEnabled ? Color.purple.opacity(0.3) : Color.white.opacity(0.1), lineWidth: 1)
        )
    }

    // MARK: - Pooled Compute Metrics
    private var pooledComputeCards: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(store.t(nl: "CPU Rekenkernen", en: "CPU Cores"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(MycoTheme.textSecondary)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(coordinator.totalPooledCores)")
                        .font(.title2.bold())
                        .foregroundColor(Color.cyan)
                    Text("cores")
                        .font(.caption2)
                        .foregroundColor(MycoTheme.textSecondary)
                }
                Text("Pi 3B + Edge")
                    .font(.system(size: 9))
                    .foregroundColor(Color.cyan.opacity(0.8))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(MycoTheme.card)
            .cornerRadius(12)

            VStack(alignment: .leading, spacing: 4) {
                Text("Neural Engine")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(MycoTheme.textSecondary)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(coordinator.totalNeuralEngineCores)")
                        .font(.title2.bold())
                        .foregroundColor(Color.purple)
                    Text("cores")
                        .font(.caption2)
                        .foregroundColor(MycoTheme.textSecondary)
                }
                Text("Apple NPU")
                    .font(.system(size: 9))
                    .foregroundColor(Color.purple.opacity(0.8))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(MycoTheme.card)
            .cornerRadius(12)

            VStack(alignment: .leading, spacing: 4) {
                Text(store.t(nl: "Gedeeld RAM", en: "Pooled RAM"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(MycoTheme.textSecondary)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(String(format: "%.1f", coordinator.totalPooledRamGb))
                        .font(.title2.bold())
                        .foregroundColor(Color.green)
                    Text("GB")
                        .font(.caption2)
                        .foregroundColor(MycoTheme.textSecondary)
                }
                Text(store.t(nl: "Beschikbaar", en: "Available"))
                    .font(.system(size: 9))
                    .foregroundColor(Color.green.opacity(0.8))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(MycoTheme.card)
            .cornerRadius(12)
        }
    }

    // MARK: - Chamber Physics Data Logger Card
    private var chamberLearningCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "waveform.path.ecg")
                    .foregroundColor(Color.cyan)
                Text(store.t(nl: "Pi Tent-Geheugen (Trainingsdata)", en: "Pi Chamber Memory (Training Data)"))
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
                Spacer()
                Text("\(coordinator.chamberStats.totalExperiences) " + store.t(nl: "events", en: "events"))
                    .font(.caption2.monospaced().bold())
                    .foregroundColor(Color.cyan)
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.t(nl: "Gem. Bevochtiger-effect", en: "Avg Humidifier Gain"))
                        .font(.system(size: 10))
                        .foregroundColor(MycoTheme.textSecondary)
                    Text(coordinator.chamberStats.avgHumidifierDeltaPct.map { String(format: "%+.1f%% RV", $0) } ?? "—")
                        .font(.caption.bold().monospaced())
                        .foregroundColor(Color.green)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 2) {
                    Text(store.t(nl: "Gem. FAE-daling", en: "Avg FAE Drop"))
                        .font(.system(size: 10))
                        .foregroundColor(MycoTheme.textSecondary)
                    Text(coordinator.chamberStats.avgFaeDeltaPct.map { String(format: "%+.1f%% RV", $0) } ?? "—")
                        .font(.caption.bold().monospaced())
                        .foregroundColor(Color.orange)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
        .background(MycoTheme.card)
        .cornerRadius(14)
    }

    // MARK: - Architecture Mode Card
    private var architectureModeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "arrow.triangle.merge")
                    .foregroundColor(MycoTheme.amber)
                Text(store.t(nl: "Architectuur: Regelsysteem Nu, Custom LLM Straks", en: "Architecture: Rule Engine Now, Custom LLM Next"))
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
            }

            HStack(alignment: .top, spacing: 10) {
                Image(systemName: coordinator.isCoPilotActive ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(Color.green)
                    .font(.headline)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 3) {
                    Text(store.t(nl: "Fase 1: Regelsysteem + Data Logging (Nu Actief)", en: "Phase 1: Rule Engine + Data Logging (Active Now)"))
                        .font(.footnote.bold())
                        .foregroundColor(.white)
                    Text(store.t(
                        nl: "De Pi stuurt veilig op vaste regels en verzamelt ondertussen echte klimaatdata uit jouw tent.",
                        en: "The Pi controls safely via rules while logging real chamber climate outcomes."
                    ))
                    .font(.caption2)
                    .foregroundColor(MycoTheme.textSecondary)
                }
            }
            .padding(10)
            .background(Color.green.opacity(0.08))
            .cornerRadius(10)

            HStack(alignment: .top, spacing: 10) {
                Image(systemName: coordinator.isAutonomousAISupremeActive ? "checkmark.circle.fill" : "lock.fill")
                    .foregroundColor(coordinator.isAutonomousAISupremeActive ? Color.purple : Color.gray)
                    .font(.headline)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(store.t(nl: "Fase 2: Custom Mesh LLM (Volgende Stap)", en: "Phase 2: Custom Mesh LLM (Next Step)"))
                            .font(.footnote.bold())
                            .foregroundColor(coordinator.isAutonomousAISupremeActive ? .white : MycoTheme.textSecondary)
                        Spacer()
                        Text(store.t(nl: "In Opbouw", en: "Building"))
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(MycoTheme.amber)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(MycoTheme.amber.opacity(0.15))
                            .cornerRadius(4)
                    }
                    Text(store.t(
                        nl: "De Camera-iPhone (Edge AI) analyseert de Pi-historie en stuurt slimme voorspellingen terug naar de Pi.",
                        en: "The Camera iPhone (Edge AI) analyzes Pi history and sends smart predictions back to the Pi."
                    ))
                    .font(.caption2)
                    .foregroundColor(MycoTheme.textSecondary)
                }
            }
            .padding(10)
            .background(Color.white.opacity(0.04))
            .cornerRadius(10)
        }
        .padding(14)
        .background(MycoTheme.card)
        .cornerRadius(14)
    }

    // MARK: - Swarm Nodes List
    private var swarmNodesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(store.t(nl: "Gekoppelde Apparaten in Mesh", en: "Connected Mesh Devices"))
                .font(.subheadline.bold())
                .foregroundColor(.white)

            ForEach(coordinator.nodes) { node in
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(node.badgeColor.opacity(0.2))
                            .frame(width: 40, height: 40)
                        Image(systemName: node.iconName)
                            .font(.subheadline)
                            .foregroundColor(node.badgeColor)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(node.deviceName)
                                .font(.footnote.bold())
                                .foregroundColor(.white)
                            if node.isCoordinator {
                                badgeTag("MAINFRAME", color: .red)
                            } else if node.platformType.lowercased() == "android" {
                                badgeTag("KIOSK", color: .teal)
                            } else if node.isDedicatedCamera && node.isComputeContributor {
                                badgeTag("CAM + AI", color: .purple)
                            } else if !node.isComputeContributor {
                                badgeTag("VIEWER", color: .gray)
                            }
                        }

                        Text(node.assignedRole)
                            .font(.caption2)
                            .foregroundColor(node.isComputeContributor ? MycoTheme.blue : MycoTheme.textSecondary)

                        HStack(spacing: 8) {
                            if node.isComputeContributor {
                                Text("CPU: \(node.cpuCores)c")
                                    .font(.system(size: 10).monospaced())
                                    .foregroundColor(MycoTheme.textSecondary)
                                Text("RAM: \(node.ramMb)MB")
                                    .font(.system(size: 10).monospaced())
                                    .foregroundColor(MycoTheme.textSecondary)
                                if node.hasNeuralEngine {
                                    Text("NPU: \(node.neuralEngineCores)c")
                                        .font(.system(size: 10).monospaced())
                                        .foregroundColor(Color.purple)
                                }
                            } else {
                                Text(store.t(nl: "Geen AI-belasting", en: "Zero AI load"))
                                    .font(.system(size: 10))
                                    .foregroundColor(Color.orange)
                            }
                        }
                    }

                    Spacer()

                    Circle()
                        .fill(node.isOnline ? Color.green : Color.gray)
                        .frame(width: 9, height: 9)
                }
                .padding(12)
                .background(MycoTheme.card)
                .cornerRadius(12)
            }
        }
    }

    private func badgeTag(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 8, weight: .black))
            .foregroundColor(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(color)
            .cornerRadius(3)
    }

    // MARK: - Co-Pilot Learning Log
    private var coPilotInsightsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(store.t(nl: "Co-Pilot Logboek", en: "Co-Pilot Log"))
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
                Spacer()
                Text(store.t(nl: "Parallel aan Regels", en: "Parallel to Rules"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(Color.green)
            }

            ForEach(coordinator.coPilotInsights) { insight in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(insight.title)
                            .font(.footnote.bold())
                            .foregroundColor(.white)
                        Spacer()
                        Text("\(insight.agreementScorePct)%")
                            .font(.caption2.bold())
                            .foregroundColor(insight.agreementScorePct > 90 ? Color.green : MycoTheme.amber)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .top, spacing: 5) {
                            Text("AI:")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(Color.purple)
                            Text(insight.aiPrediction)
                                .font(.caption2)
                                .foregroundColor(.white.opacity(0.9))
                        }
                        HStack(alignment: .top, spacing: 5) {
                            Text("Regels:")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(Color.green)
                            Text(insight.ruleEngineAction)
                                .font(.caption2)
                                .foregroundColor(MycoTheme.textSecondary)
                        }
                    }

                    HStack {
                        Image(systemName: "cpu")
                            .font(.system(size: 9))
                            .foregroundColor(MycoTheme.textSecondary)
                        Text(insight.executedByNode)
                            .font(.system(size: 9))
                            .foregroundColor(MycoTheme.textSecondary)
                        Spacer()
                        Text(insight.timestamp.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 9))
                            .foregroundColor(MycoTheme.textSecondary)
                    }
                }
                .padding(12)
                .background(MycoTheme.card)
                .cornerRadius(12)
            }
        }
    }
}
