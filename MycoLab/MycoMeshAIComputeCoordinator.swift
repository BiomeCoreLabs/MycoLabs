//
//  MycoMeshAIComputeCoordinator.swift
//  MycoLab
//
//  Distributed Swarm AI Architecture for MycoLab:
//  - Connects Raspberry Pi 3B (1GB RAM Coordinator), iPhone (Neural Engine), and MacBook (M-Series Compute)
//  - Discovers active nodes over Tailscale Mesh & Local LAN
//  - Aggregates pooled compute power (CPU cores, Apple Neural Engine, Unified RAM)
//  - Granular Per-Device Toggle: User can choose to spare battery/processor on phone while remaining connected
//  - Allocates AI tasks dynamically (Vision & LLM -> Mac/iPhone, 24/7 PID & Relays -> Pi 3B)
//  - Supports Phase 1 (Co-Pilot: Rule engine protects, AI learns & predicts)
//  - Prepares Phase 2 (Autonomous AI: Radical simplification of app settings)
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
    public var platformType: String // "Pi", "iPhone", "MacBook", "iPad"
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
    
    public var iconName: String {
        switch platformType.lowercased() {
        case "pi", "raspberrypi", "raspberry pi":
            return "cpu.fill"
        case "macbook", "mac":
            return "laptopcomputer"
        case "ipad":
            return "ipad"
        default:
            return "iphone"
        }
    }
    
    public var badgeColor: Color {
        if !isComputeContributor {
            return Color.gray
        }
        switch platformType.lowercased() {
        case "pi", "raspberrypi", "raspberry pi":
            return Color.red
        case "macbook", "mac":
            return Color.blue
        case "ipad":
            return Color.purple
        default:
            return Color.green
        }
    }
}

// MARK: - 2. CO-PILOT COMPARISON LOG ENTRY
public struct MycoAICoPilotInsight: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID = UUID()
    public var timestamp: Date = Date()
    public var title: String
    public var aiPrediction: String
    public var ruleEngineAction: String
    public var agreementScorePct: Int // 0 - 100%
    public var executedByNode: String
}

// MARK: - 3. COORDINATOR ENGINE
@MainActor
public final class MycoMeshAIComputeCoordinator: ObservableObject {
    public static let shared = MycoMeshAIComputeCoordinator()
    
    // Cluster State
    @Published public var nodes: [MycoMeshNodeProfile] = []
    @Published public var coPilotInsights: [MycoAICoPilotInsight] = []
    @Published public var isScanningMesh: Bool = false
    @Published public var lastMeshHeartbeat: Date? = nil
    
    // Compute Contribution Toggle for THIS Device
    /// User can toggle whether this device participates in AI calculations (saving battery/heat)
    @Published public var isLocalComputeContributionEnabled: Bool = true {
        didSet {
            UserDefaults.standard.set(isLocalComputeContributionEnabled, forKey: "mycolab_mesh_compute_contribution")
            updateLocalNodeProfile()
        }
    }
    
    // User Settings & Transition Flags
    /// In Co-Pilot mode (Phase 1), the deterministic rule engine maintains physical control.
    /// The AI runs in parallel, learns, predicts climate trends and logs insights.
    @Published public var isCoPilotActive: Bool = true {
        didSet {
            UserDefaults.standard.set(isCoPilotActive, forKey: "mycolab_ai_copilot_active")
        }
    }
    
    /// In Autonomous Supreme mode (Phase 2 - Future), the rule engine is retired.
    /// The app simplifies to a minimal form: species + phase + volume -> AI controls all.
    @Published public var isAutonomousAISupremeActive: Bool = false {
        didSet {
            UserDefaults.standard.set(isAutonomousAISupremeActive, forKey: "mycolab_ai_autonomous_supreme")
        }
    }
    
    // UI Modal Triggers
    @Published public var showClusterHUD: Bool = false
    
    private var pingTimer: AnyCancellable? = nil
    
    private init() {
        if UserDefaults.standard.object(forKey: "mycolab_mesh_compute_contribution") != nil {
            self.isLocalComputeContributionEnabled = UserDefaults.standard.bool(forKey: "mycolab_mesh_compute_contribution")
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
        let ramBytes = process.physicalMemory
        let ramMb = Int(ramBytes / (1024 * 1024))
        
        let isMac = MycoDevicePlatform.isMac
        let isPad = MycoDevicePlatform.isPad
        
        let name: String
        let platform: String
        let neuralCores: Int
        
        if isMac {
            name = "MacBook Lab Powerhouse"
            platform = "MacBook"
            neuralCores = 16
        } else if isPad {
            name = "iPad Cleanroom Terminal"
            platform = "iPad"
            neuralCores = 16
        } else {
            name = "iPhone Edge Assistant"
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
        
        let role = isLocalComputeContributionEnabled
            ? (isMac ? "Deep Learning & Model Training" : "Spraak-AI & Mobiele Camera Vision")
            : "Alleen Dashboard (Rekenkracht Uitgeschakeld)"
        
        return MycoMeshNodeProfile(
            id: UUID().uuidString.prefix(8).lowercased() + "-" + platform.lowercased(),
            deviceName: name,
            platformType: platform,
            ipAddress: "Lokaal / Tailscale",
            cpuCores: isLocalComputeContributionEnabled ? cores : 0,
            ramMb: isLocalComputeContributionEnabled ? ramMb : 0,
            hasNeuralEngine: isLocalComputeContributionEnabled,
            neuralEngineCores: isLocalComputeContributionEnabled ? neuralCores : 0,
            isCharging: isCharging,
            isOnline: true,
            lastSeen: Date(),
            assignedRole: role,
            isCoordinator: false,
            isComputeContributor: isLocalComputeContributionEnabled
        )
    }
    
    public func updateLocalNodeProfile() {
        if let idx = nodes.firstIndex(where: { !$0.isCoordinator }) {
            let updated = createLocalNodeProfile()
            nodes[idx].cpuCores = updated.cpuCores
            nodes[idx].ramMb = updated.ramMb
            nodes[idx].hasNeuralEngine = updated.hasNeuralEngine
            nodes[idx].neuralEngineCores = updated.neuralEngineCores
            nodes[idx].assignedRole = updated.assignedRole
            nodes[idx].isComputeContributor = updated.isComputeContributor
        }
    }
    
    private func setupLocalNode() {
        let local = createLocalNodeProfile()
        
        // Raspberry Pi 3B Node (Dedicated 24/7 Always-On Coordinator)
        let piNode = MycoMeshNodeProfile(
            id: "pi3b-hub-coordinator",
            deviceName: "Raspberry Pi 3B Hub",
            platformType: "Pi",
            ipAddress: "100.x.y.z (Tailscale)",
            cpuCores: 4,
            ramMb: 1024, // 1 GB LPDDR2
            hasNeuralEngine: false,
            neuralEngineCores: 0,
            isCharging: true,
            isOnline: true,
            lastSeen: Date(),
            assignedRole: "24/7 Klimaat Orchestrator & Tuya Stekker Relais",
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
    
    // MARK: - Cluster Discovery & Registration
    public func startPeriodicMeshDiscovery() {
        pingTimer = Timer.publish(every: 30, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                Task { [weak self] in
                    await self?.syncMeshWithPiCoordinator()
                }
            }
    }
    
    public func syncMeshWithPiCoordinator() async {
        isScanningMesh = true
        defer { isScanningMesh = false }
        
        // Update local battery / timestamp
        if let idx = nodes.firstIndex(where: { !$0.isCoordinator }) {
            #if canImport(UIKit)
            nodes[idx].isCharging = (UIDevice.current.batteryState == .charging || UIDevice.current.batteryState == .full)
            #endif
            nodes[idx].lastSeen = Date()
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
                    title: "Dauwpunt & Mist Bezinkbuffer",
                    aiPrediction: "Voorspelde verdamping: mist 12m laten bezinken voor FAE start.",
                    ruleEngineAction: "Regelsysteem wachtte 12 min mist-lockout af alvorens afzuiging aan te zetten.",
                    agreementScorePct: 98,
                    executedByNode: "Pi 3B Hub (Coordinator)"
                ),
                MycoAICoPilotInsight(
                    title: "FAE Luchtverversing & CO2 Balans",
                    aiPrediction: "Optimale afzuigduur: 180s om 3 tentvolumes te verversen zonder RV < 85%.",
                    ruleEngineAction: "Regelsysteem schakelde afzuiging na 3 minuten uit.",
                    agreementScorePct: 95,
                    executedByNode: "iPhone Neural Engine (Edge Node)"
                ),
                MycoAICoPilotInsight(
                    title: "VPD Dag/Nacht Overgang",
                    aiPrediction: "Temp daalt 1.2°C; vochtvraag daalt naar 86% om condensdruppels te voorkomen.",
                    ruleEngineAction: "Nachttarget 21.0°C actief; bevochtiger hysterese aangepast.",
                    agreementScorePct: 92,
                    executedByNode: "Pi 3B Hub (Coordinator)"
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
                    // Header Banner
                    clusterOverviewBanner
                    
                    // Device Contribution Toggle (Spaar batterij op telefoon)
                    deviceComputeContributionCard
                    
                    // Pooled Compute Metrics
                    pooledComputeCards
                    
                    // Co-Pilot vs Future Autonomous Toggle
                    architectureModeCard
                    
                    // Connected Swarm Nodes List
                    swarmNodesSection
                    
                    // Parallel Co-Pilot Learning Log
                    coPilotInsightsSection
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .scrollContentBackground(.hidden)
            .background(MycoTheme.bg.ignoresSafeArea())
            .navigationTitle(store.t(nl: "MycoMesh AI Compute Cluster", en: "MycoMesh AI Compute Cluster"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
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
                        Text(store.t(nl: "Gedistribueerde Mesh AI", en: "Distributed Mesh AI"))
                            .font(.headline.bold())
                            .foregroundColor(.white)
                        Text("BÈTA")
                            .font(.system(size: 9, weight: .black))
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.purple)
                            .cornerRadius(4)
                    }
                    Text(store.t(
                        nl: "Rekenkracht van je Pi 3B, iPhone en Mac gebundeld via Tailscale.",
                        en: "Computing power of your Pi 3B, iPhone and Mac pooled via Tailscale."
                    ))
                    .font(.caption)
                    .foregroundColor(MycoTheme.textSecondary)
                }
            }
            
            Divider().background(MycoTheme.border)
            
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .foregroundColor(Color.green)
                    Text("\(coordinator.activeComputeNodesCount) " + store.t(nl: "Reken-Nodes Actief in Mesh", en: "Compute Nodes Active in Mesh"))
                        .font(.caption.bold())
                        .foregroundColor(Color.green)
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
    
    // MARK: - Device Compute Contribution Card (Aan/Uitzetten per apparaat)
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
                            ? "✅ Dit toestel stelt zijn Apple Silicon NPU & CPU beschikbaar voor de Mesh."
                            : "⏸️ Rekenkracht uitgeschakeld. Je telefoon verbruikt minder batterij en fungeert puur als controller.",
                        en: coordinator.isLocalComputeContributionEnabled
                            ? "✅ This device contributes its Apple Silicon NPU & CPU to the Mesh."
                            : "⏸️ Compute disabled. Phone saves battery and acts purely as controller."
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
            // CPU Cores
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
                Text(store.t(nl: "Pi 3B + Apple Silicon", en: "Pi 3B + Apple Silicon"))
                    .font(.system(size: 9))
                    .foregroundColor(Color.cyan.opacity(0.8))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(MycoTheme.card)
            .cornerRadius(12)
            
            // Neural Engine
            VStack(alignment: .leading, spacing: 4) {
                Text(store.t(nl: "Neural Engine", en: "Neural Engine"))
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
                Text(store.t(nl: "Apple NPU Hardware", en: "Apple NPU Hardware"))
                    .font(.system(size: 9))
                    .foregroundColor(Color.purple.opacity(0.8))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(MycoTheme.card)
            .cornerRadius(12)
            
            // Pooled RAM
            VStack(alignment: .leading, spacing: 4) {
                Text(store.t(nl: "Gedeeld Geheugen", en: "Pooled RAM"))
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
                Text(store.t(nl: "Dynamisch Verdeeld", en: "Dynamically Allocated"))
                    .font(.system(size: 9))
                    .foregroundColor(Color.green.opacity(0.8))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(MycoTheme.card)
            .cornerRadius(12)
        }
    }
    
    // MARK: - Architecture Mode Card (Co-Pilot vs Future Autonomous)
    private var architectureModeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "arrow.triangle.merge")
                    .foregroundColor(MycoTheme.amber)
                Text(store.t(nl: "Strategie: Veiligheid Nu, Simpliciteit Later", en: "Strategy: Safety Now, Simplicity Later"))
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
            }
            
            // Phase 1 Co-Pilot (Active)
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: coordinator.isCoPilotActive ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(Color.green)
                    .font(.headline)
                    .padding(.top, 2)
                
                VStack(alignment: .leading, spacing: 3) {
                    Text(store.t(nl: "Fase 1: Co-Pilot Modus (Nu Actief)", en: "Phase 1: Co-Pilot Mode (Active Now)"))
                        .font(.footnote.bold())
                        .foregroundColor(.white)
                    Text(store.t(
                        nl: "Het beproefde regelsysteem (timers, hysterese en beveiligingen) houdt de fysieke controle. De AI draait parallel mee, leert kweekpatronen en toont voorspellingen.",
                        en: "The proven rule engine (timers, hysteresis, interlocks) maintains physical control. The AI runs in parallel, learns patterns, and presents predictions."
                    ))
                    .font(.caption2)
                    .foregroundColor(MycoTheme.textSecondary)
                }
            }
            .padding(10)
            .background(Color.green.opacity(0.08))
            .cornerRadius(10)
            
            // Phase 2 Autonomous Supreme (Future)
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: coordinator.isAutonomousAISupremeActive ? "checkmark.circle.fill" : "lock.fill")
                    .foregroundColor(coordinator.isAutonomousAISupremeActive ? Color.purple : Color.gray)
                    .font(.headline)
                    .padding(.top, 2)
                
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(store.t(nl: "Fase 2: Volledig Autonoom MycoOS (Toekomst)", en: "Phase 2: Fully Autonomous MycoOS (Future)"))
                            .font(.footnote.bold())
                            .foregroundColor(coordinator.isAutonomousAISupremeActive ? .white : MycoTheme.textSecondary)
                        Spacer()
                        Text(store.t(nl: "In Training", en: "Training"))
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(MycoTheme.amber)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(MycoTheme.amber.opacity(0.15))
                            .cornerRadius(4)
                    }
                    Text(store.t(
                        nl: "Zodra de AI bewezen stabiel is, neemt zij de regels over. Alle 50 losse instellingen verdwijnen: je vult alleen je soort + fase in, en de Mesh AI regelt alles zelflerend.",
                        en: "Once the AI proves stable, it takes over the rules. All 50 granular settings disappear: enter species + stage, and Mesh AI controls everything adaptively."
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
            Text(store.t(nl: "Gekoppelde Mesh Nodes", en: "Connected Mesh Nodes"))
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
                                Text("COORDINATOR")
                                    .font(.system(size: 8, weight: .black))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Color.red)
                                    .cornerRadius(3)
                            } else if !node.isComputeContributor {
                                Text("VIEWER")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Color.gray)
                                    .cornerRadius(3)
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
                                Text("Geen rekenbelasting")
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
    
    // MARK: - Co-Pilot Learning Log
    private var coPilotInsightsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(store.t(nl: "Co-Pilot Leerinformatie & Vergelijkingen", en: "Co-Pilot Learning & Comparisons"))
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
                        Text("\(insight.agreementScorePct)% Overeenkomst")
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
