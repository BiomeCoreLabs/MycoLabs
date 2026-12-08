//
//  MycoMeshAIComputeCoordinator.swift
//  MycoLab
//
//  Distributed Swarm AI Architecture for MycoLab:
//  - Raspberry Pi 3B (1GB RAM) acts as the 24/7 Mainframe Coordinator, rule-engine safety anchor,
//    and chamber experience data logger
//  - Dedicated Camera iPhone (always plugged in) provides idle Apple Neural Engine compute
//    (CoreML + Edge Co-Pilot physics analysis) while strictly protecting livestream & camera
//    capture via thermal throttling and `.utility` background priority
//  - Personal Monitoring iPhone defaults to controller/viewer mode to preserve battery
//  - Galaxy S6 (WallPanel Pro) appears as a lightweight Cleanroom Kiosk viewer node
//  - Phase 1 (Co-Pilot): Rule engine controls hardware, Edge AI predicts & scores agreement
//  - Phase 2 (Autonomous AI): Unlocks controlled Sovereign Custom Model control once validated
//

import Foundation
import SwiftUI
import Combine
import CoreML
import UniformTypeIdentifiers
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
    public var modelStatus: String? = nil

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

// MARK: - 2. CHAMBER PHYSICS, FORECAST & CO-PILOT MODELS
public struct MycoMeshChamberStats: Codable, Equatable, Sendable {
    public var totalExperiences: Int = 0
    public var humidifierSamples: Int = 0
    public var avgHumidifierDeltaPct: Double? = nil
    public var humidifierRatePctPerMin: Double? = nil
    public var faeSamples: Int = 0
    public var avgFaeDeltaPct: Double? = nil
    public var faeRatePctPerMin: Double? = nil
    public var naturalDriftPctPerHr: Double? = nil
    public var avgTempC: Double? = nil
    public var avgHumidityPct: Double? = nil
    public var avgVpdKpa: Double? = nil

    public init(
        totalExperiences: Int = 0,
        humidifierSamples: Int = 0,
        avgHumidifierDeltaPct: Double? = nil,
        humidifierRatePctPerMin: Double? = nil,
        faeSamples: Int = 0,
        avgFaeDeltaPct: Double? = nil,
        faeRatePctPerMin: Double? = nil,
        naturalDriftPctPerHr: Double? = nil,
        avgTempC: Double? = nil,
        avgHumidityPct: Double? = nil,
        avgVpdKpa: Double? = nil
    ) {
        self.totalExperiences = totalExperiences
        self.humidifierSamples = humidifierSamples
        self.avgHumidifierDeltaPct = avgHumidifierDeltaPct
        self.humidifierRatePctPerMin = humidifierRatePctPerMin
        self.faeSamples = faeSamples
        self.avgFaeDeltaPct = avgFaeDeltaPct
        self.faeRatePctPerMin = faeRatePctPerMin
        self.naturalDriftPctPerHr = naturalDriftPctPerHr
        self.avgTempC = avgTempC
        self.avgHumidityPct = avgHumidityPct
        self.avgVpdKpa = avgVpdKpa
    }

    enum CodingKeys: String, CodingKey {
        case totalExperiences = "total_experiences"
        case humidifierSamples = "humidifier_samples"
        case avgHumidifierDeltaPct = "avg_humidifier_delta_pct"
        case humidifierRatePctPerMin = "humidifier_rate_pct_per_min"
        case faeSamples = "fae_samples"
        case avgFaeDeltaPct = "avg_fae_delta_pct"
        case faeRatePctPerMin = "fae_rate_pct_per_min"
        case naturalDriftPctPerHr = "natural_drift_pct_per_hr"
        case avgTempC = "avg_temp_c"
        case avgHumidityPct = "avg_humidity_pct"
        case avgVpdKpa = "avg_vpd_kpa"
    }
}

public struct MycoMeshCoPilotSummary: Codable, Equatable, Sendable {
    public var insightsCount: Int = 0
    public var avgAgreementScorePct: Int = 0
    public var phase2ReadinessPct: Int = 0
    public var readyForPhase2: Bool = false
    public var outcomeSamples: Int = 0

    public init(
        insightsCount: Int = 0,
        avgAgreementScorePct: Int = 0,
        phase2ReadinessPct: Int = 0,
        readyForPhase2: Bool = false,
        outcomeSamples: Int = 0
    ) {
        self.insightsCount = insightsCount
        self.avgAgreementScorePct = avgAgreementScorePct
        self.phase2ReadinessPct = phase2ReadinessPct
        self.readyForPhase2 = readyForPhase2
        self.outcomeSamples = outcomeSamples
    }

    enum CodingKeys: String, CodingKey {
        case insightsCount = "insights_count"
        case avgAgreementScorePct = "avg_agreement_score_pct"
        case phase2ReadinessPct = "phase2_readiness_pct"
        case readyForPhase2 = "ready_for_phase2"
        case outcomeSamples = "outcome_samples"
    }
}

public struct MycoMeshForecastSnapshot: Codable, Equatable, Sendable {
    public var timestamp: Double? = nil
    public var humidityPct: Double? = nil
    public var tempC: Double? = nil
    public var vpdKpa: Double? = nil
    public var targetHumidityPct: Double = 90.0
    public var targetTempC: Double = 22.0
    public var sensorAgeSec: Double? = nil
    public var humidifierOn: Bool = false
    public var fanOn: Bool = false
    public var lightOn: Bool = false
    public var exhaustLocked: Bool = false
    public var lockRemainingSec: Int = 0
    public var expectedAction: String = "HOLD"
    public var recommendedHumidifierDurationMin: Int = 3
    public var predictedHumidity15mPct: Double? = nil
    public var confidencePct: Int = 65
    public var reasonNl: String = ""
    public var reasonEn: String = ""
    public var llmContextPrompt: String = ""

    enum CodingKeys: String, CodingKey {
        case timestamp
        case humidityPct = "humidity_pct"
        case tempC = "temp_c"
        case vpdKpa = "vpd_kpa"
        case targetHumidityPct = "target_humidity_pct"
        case targetTempC = "target_temp_c"
        case sensorAgeSec = "sensor_age_sec"
        case humidifierOn = "humidifier_on"
        case fanOn = "fan_on"
        case lightOn = "light_on"
        case exhaustLocked = "exhaust_locked"
        case lockRemainingSec = "lock_remaining_sec"
        case expectedAction = "expected_action"
        case recommendedHumidifierDurationMin = "recommended_humidifier_duration_min"
        case predictedHumidity15mPct = "predicted_humidity_15m_pct"
        case confidencePct = "confidence_pct"
        case reasonNl = "reason_nl"
        case reasonEn = "reason_en"
        case llmContextPrompt = "llm_context_prompt"
    }
}

public struct MycoMeshExperienceSample: Codable, Equatable, Sendable {
    public var timestamp: Double? = nil
    public var timeStr: String? = nil
    public var deviceName: String? = nil
    public var deviceType: String? = nil
    public var action: String? = nil
    public var trigger: String? = nil
    public var durationSec: Double? = nil
    public var tempC: Double? = nil
    public var humidityPct: Double? = nil
    public var vpdKpa: Double? = nil
    public var humidityDeltaPct: Double? = nil
    public var ratePctPerMin: Double? = nil

    enum CodingKeys: String, CodingKey {
        case timestamp
        case timeStr = "time_str"
        case deviceName = "device_name"
        case deviceType = "device_type"
        case action
        case trigger
        case durationSec = "duration_sec"
        case tempC = "temp_c"
        case humidityPct = "humidity_pct"
        case vpdKpa = "vpd_kpa"
        case humidityDeltaPct = "humidity_delta_pct"
        case ratePctPerMin = "rate_pct_per_min"
    }
}

public struct MycoMeshEdgeModelStatus: Equatable, Sendable {
    public var engineModeLabel: String = "Edge Fysica + Co-Pilot"
    public var importedModelName: String? = nil
    public var importedModelFormat: String? = nil // "mlpackage", "mlmodelc", "mlmodel", "gguf"
    public var importedModelSizeMb: Double? = nil
    public var isCoreMLReady: Bool = false
    public var lastInferenceDurationMs: Int? = nil
    public var totalCoPilotCycles: Int = 0
    public var lastCycleTimestamp: Date? = nil
    public var lastError: String? = nil
}

public struct MycoEdgeCoPilotEvaluation: Equatable, Sendable {
    public var title: String
    public var aiPrediction: String
    public var ruleEngineAction: String
    public var agreementScorePct: Int
    public var engineTag: String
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
    let model_status: String?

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
            thermalState: thermal_state ?? "nominal",
            modelStatus: model_status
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
    let copilot_summary: MycoMeshCoPilotSummary?
    let insights: [PiMeshInsightDTO]?
}

struct PiMeshContextResponseDTO: Codable {
    let success: Bool
    let server_time: Double?
    let stats: MycoMeshChamberStats?
    let forecast: MycoMeshForecastSnapshot?
    let copilot_summary: MycoMeshCoPilotSummary?
    let recent_experiences: [MycoMeshExperienceSample]?
}

private struct PiMeshInsightPostResponseDTO: Codable {
    let success: Bool
    let copilot_summary: MycoMeshCoPilotSummary?
    let insights: [PiMeshInsightDTO]?
}

// MARK: - 3. SOVEREIGN LOCAL MODEL VAULT (CoreML Neural Engine & GGUF Drop-In)
public final class MycoMeshLocalModelVault: @unchecked Sendable {
    public static let shared = MycoMeshLocalModelVault()

    private let lock = NSLock()
    private var loadedCoreMLModel: MLModel? = nil
    private var activeModelName: String? = nil
    private var activeModelFormat: String? = nil
    private var activeModelSizeMb: Double? = nil

    private init() {}

    public static func modelsDirectoryURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("MycoMeshModels", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    public func discoverAndLoadLocalModel() -> MycoMeshEdgeModelStatus {
        let fm = FileManager.default
        let dir = Self.modelsDirectoryURL()
        var discoveredURL: URL? = nil
        var ext = ""

        if let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) {
            // Prefer compiled .mlmodelc, then .mlpackage, then .mlmodel, then .gguf
            let priority = ["mlmodelc", "mlpackage", "mlmodel", "gguf"]
            for p in priority {
                if let match = items.first(where: { $0.pathExtension.lowercased() == p }) {
                    discoveredURL = match
                    ext = p
                    break
                }
            }
        }

        if discoveredURL == nil, let bundled = Bundle.main.url(forResource: "MycoMeshCoPilot", withExtension: "mlmodelc") {
            discoveredURL = bundled
            ext = "mlmodelc"
        }

        guard let modelURL = discoveredURL else {
            lock.lock()
            loadedCoreMLModel = nil
            activeModelName = nil
            activeModelFormat = nil
            activeModelSizeMb = nil
            lock.unlock()
            return MycoMeshEdgeModelStatus(
                engineModeLabel: "Edge Fysica + Co-Pilot",
                importedModelName: nil,
                importedModelFormat: nil,
                importedModelSizeMb: nil,
                isCoreMLReady: false
            )
        }

        let sizeMb = Self.computeSizeMb(at: modelURL)
        if ext == "gguf" {
            lock.lock()
            loadedCoreMLModel = nil
            activeModelName = modelURL.lastPathComponent
            activeModelFormat = "gguf"
            activeModelSizeMb = sizeMb
            lock.unlock()
            return MycoMeshEdgeModelStatus(
                engineModeLabel: "Sovereign GGUF Gewicht + Edge Co-Pilot",
                importedModelName: modelURL.lastPathComponent,
                importedModelFormat: "gguf",
                importedModelSizeMb: sizeMb,
                isCoreMLReady: false
            )
        }

        // CoreML model (.mlmodelc, .mlpackage, .mlmodel) -> compile if uncompiled and load on Apple Neural Engine
        do {
            var compiledURL = modelURL
            if ext != "mlmodelc" {
                let targetCompiled = dir.appendingPathComponent(modelURL.deletingPathExtension().lastPathComponent + ".mlmodelc")
                let tempCompiled = try MLModel.compileModel(at: modelURL)
                if fm.fileExists(atPath: targetCompiled.path) {
                    try? fm.removeItem(at: targetCompiled)
                }
                try fm.copyItem(at: tempCompiled, to: targetCompiled)
                try? fm.removeItem(at: tempCompiled)
                compiledURL = targetCompiled
            }

            let config = MLModelConfiguration()
            config.computeUnits = .cpuAndNeuralEngine
            let model = try MLModel(contentsOf: compiledURL, configuration: config)

            lock.lock()
            loadedCoreMLModel = model
            activeModelName = modelURL.deletingPathExtension().lastPathComponent
            activeModelFormat = "mlmodelc"
            activeModelSizeMb = sizeMb
            lock.unlock()

            return MycoMeshEdgeModelStatus(
                engineModeLabel: "CoreML Apple Neural Engine",
                importedModelName: modelURL.lastPathComponent,
                importedModelFormat: ext,
                importedModelSizeMb: sizeMb,
                isCoreMLReady: true
            )
        } catch {
            lock.lock()
            loadedCoreMLModel = nil
            activeModelName = modelURL.lastPathComponent
            activeModelFormat = ext
            activeModelSizeMb = sizeMb
            lock.unlock()

            return MycoMeshEdgeModelStatus(
                engineModeLabel: "Edge Fysica + Co-Pilot (CoreML fallback)",
                importedModelName: modelURL.lastPathComponent,
                importedModelFormat: ext,
                importedModelSizeMb: sizeMb,
                isCoreMLReady: false,
                lastError: error.localizedDescription
            )
        }
    }

    public func importModel(from sourceURL: URL) throws -> MycoMeshEdgeModelStatus {
        let fm = FileManager.default
        let dir = Self.modelsDirectoryURL()
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { sourceURL.stopAccessingSecurityScopedResource() }
        }

        let ext = sourceURL.pathExtension.lowercased()
        guard ["mlpackage", "mlmodelc", "mlmodel", "gguf"].contains(ext) else {
            throw NSError(domain: "MycoMeshModelVault", code: 400, userInfo: [
                NSLocalizedDescriptionKey: "Alleen .mlpackage, .mlmodelc, .mlmodel of .gguf bestanden worden ondersteund."
            ])
        }

        // Keep vault tidy: remove previously imported custom models
        if let existing = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for item in existing {
                try? fm.removeItem(at: item)
            }
        }

        let destURL = dir.appendingPathComponent(sourceURL.lastPathComponent)
        try fm.copyItem(at: sourceURL, to: destURL)
        return discoverAndLoadLocalModel()
    }

    public func clearImportedModels() -> MycoMeshEdgeModelStatus {
        let fm = FileManager.default
        let dir = Self.modelsDirectoryURL()
        if let existing = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for item in existing {
                try? fm.removeItem(at: item)
            }
        }
        return discoverAndLoadLocalModel()
    }

    /// Runs optional CoreML regression/classification inference on the Apple Neural Engine.
    public func predictHumidifierDeltaPct(
        humidityPct: Double,
        tempC: Double,
        targetHumidityPct: Double,
        humidifierRatePctPerMin: Double,
        faeRatePctPerMin: Double
    ) -> Double? {
        lock.lock()
        let model = loadedCoreMLModel
        lock.unlock()
        guard let model else { return nil }

        let inputMap: [String: Any] = [
            "humidity_pct": humidityPct,
            "temp_c": tempC,
            "target_humidity_pct": targetHumidityPct,
            "humidifier_rate_pct_per_min": humidifierRatePctPerMin,
            "fae_rate_pct_per_min": faeRatePctPerMin
        ]

        // Only populate keys that the imported CoreML model actually expects
        var filtered: [String: Any] = [:]
        for key in model.modelDescription.inputDescriptionsByName.keys {
            if let val = inputMap[key] {
                filtered[key] = val
            }
        }
        guard !filtered.isEmpty, let provider = try? MLDictionaryFeatureProvider(dictionary: filtered) else {
            return nil
        }
        guard let output = try? model.prediction(from: provider) else {
            return nil
        }

        for outKey in output.featureNames {
            if let value = output.featureValue(for: outKey)?.doubleValue, value.isFinite {
                return value
            }
        }
        return nil
    }

    private static func computeSizeMb(at url: URL) -> Double {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0.0 }
        if !isDir.boolValue {
            let bytes = (try? fm.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.doubleValue ?? 0.0
            return (bytes / (1024.0 * 1024.0))
        }
        var total: Double = 0.0
        if let enumFiles = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let fileURL as URL in enumFiles {
                if let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
                    total += Double(size)
                }
            }
        }
        return total / (1024.0 * 1024.0)
    }
}

// MARK: - 4. PURE EDGE CO-PILOT EVALUATION ENGINE (Testbare Fysica + CoreML Augmentatie)
public enum MycoEdgeAICoPilotEngine {
    public static func evaluateChamber(
        forecast: MycoMeshForecastSnapshot,
        stats: MycoMeshChamberStats,
        recentExperiences: [MycoMeshExperienceSample],
        coreMLPredictedDelta: Double?
    ) -> MycoEdgeCoPilotEvaluation {
        let curHum = forecast.humidityPct ?? stats.avgHumidityPct
        let targetHum = forecast.targetHumidityPct
        let humRate = stats.humidifierRatePctPerMin ?? 1.6
        let faeRate = stats.faeRatePctPerMin ?? -1.2

        // Inspect recent humidifier outcomes for overshoot detection
        let recentHumDeltas = recentExperiences
            .filter { $0.deviceType == "Humidifier" }
            .compactMap { $0.humidityDeltaPct }
        let avgRecentGain = recentHumDeltas.isEmpty ? (stats.avgHumidifierDeltaPct ?? 4.0) : (recentHumDeltas.reduce(0, +) / Double(recentHumDeltas.count))

        var recMinutes = forecast.recommendedHumidifierDurationMin
        var edgeNote = ""
        var scoreAdjust = 0

        if let mlDelta = coreMLPredictedDelta {
            edgeNote = String(format: "CoreML NPU voorspelt %+.1f%% RV per bevochtigingscyclus. ", mlDelta)
            if mlDelta > 5.5 && recMinutes > 2 {
                recMinutes = max(1, recMinutes - 1)
                scoreAdjust -= 2
            }
        }

        if let curHum {
            let gap = targetHum - curHum
            if gap > 2.5 && avgRecentGain > 5.5 && recMinutes > 2 {
                recMinutes = max(1, recMinutes - 1)
                edgeNote += "Recente cycli toonden snelle nevelstijging (\(String(format: "+%.1f%%", avgRecentGain))); advies gekalibreerd naar ~\(recMinutes) min tegen condens-overshoot."
            } else if gap > 2.5 {
                let est = max(1, min(12, Int(round(gap / max(0.4, humRate)))))
                recMinutes = est
                edgeNote += "RV \(String(format: "%.1f%%", curHum)) vraagt ~\(est) min mist bij \(String(format: "+%.1f%%/min", humRate)); prognose \(String(format: "%.1f%%", min(99.0, curHum + Double(est) * humRate)))."
            } else if curHum >= targetHum + 4.0 && !forecast.exhaustLocked {
                edgeNote += "RV \(String(format: "%.1f%%", curHum)) zit ruim boven doel (\(String(format: "%.0f%%", targetHum))); FAE-luchtverversing (\(String(format: "%.1f%%/min", faeRate))) voorkomt verstikking."
            } else {
                let proj15 = forecast.predictedHumidity15mPct ?? curHum
                edgeNote += "Tent stabiel (\(String(format: "%.1f%%", curHum)) RV, 15m prognose \(String(format: "%.1f%%", proj15))). Gehele systeem in evenwicht."
            }
        } else {
            edgeNote += forecast.reasonNl.isEmpty
                ? "Wachtend op eerste optische sensorpuls; analyseert schakellogs op de Pi."
                : forecast.reasonNl
        }

        let ruleDesc: String
        switch forecast.expectedAction {
        case "HUMIDIFIER_ON":
            ruleDesc = "Pi Regelsysteem: Bevochtiger AAN (advies \(recMinutes) min)"
        case "HUMIDIFIER_OFF":
            ruleDesc = "Pi Regelsysteem: Bevochtiger UIT (doel bereikt)"
        case "FAE_ON":
            ruleDesc = "Pi Regelsysteem: FAE Ventilatie AAN"
        case "FAE_OFF":
            ruleDesc = "Pi Regelsysteem: FAE Ventilatie UIT"
        default:
            ruleDesc = forecast.exhaustLocked
                ? "Pi Regelsysteem: Nevel-lockout actief (\(forecast.lockRemainingSec)s)"
                : "Pi Regelsysteem: Stabiele wachtstand (HOLD)"
        }

        let baseConf = forecast.confidencePct + (coreMLPredictedDelta != nil ? 4 : 0) + scoreAdjust
        let agreement = max(55, min(99, baseConf))
        let engineTag = coreMLPredictedDelta != nil ? "CoreML NPU" : "Edge Co-Pilot"

        return MycoEdgeCoPilotEvaluation(
            title: coreMLPredictedDelta != nil ? "Neural Engine Co-Pilot Analyse" : "Edge Fysica Co-Pilot Analyse",
            aiPrediction: edgeNote.trimmingCharacters(in: .whitespaces),
            ruleEngineAction: ruleDesc,
            agreementScorePct: agreement,
            engineTag: engineTag
        )
    }
}

// MARK: - 5. COORDINATOR ENGINE
@MainActor
public final class MycoMeshAIComputeCoordinator: ObservableObject {
    public static let shared = MycoMeshAIComputeCoordinator()

    // Cluster State
    @Published public var nodes: [MycoMeshNodeProfile] = []
    @Published public var coPilotInsights: [MycoAICoPilotInsight] = []
    @Published public var chamberStats: MycoMeshChamberStats = MycoMeshChamberStats()
    @Published public var copilotSummary: MycoMeshCoPilotSummary = MycoMeshCoPilotSummary()
    @Published public var latestForecast: MycoMeshForecastSnapshot? = nil
    @Published public var edgeModelStatus: MycoMeshEdgeModelStatus = MycoMeshEdgeModelStatus()
    @Published public var isScanningMesh: Bool = false
    @Published public var isRunningCoPilotCycle: Bool = false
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

    /// In Autonomous Supreme mode (Phase 2), the Custom Mesh LLM takes over after Co-Pilot validation.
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
    private var lastAutoCoPilotRun: Date = .distantPast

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
        seedInitialInsights()
        refreshLocalModelStatusAsync()
        startPeriodicMeshDiscovery()
    }

    // MARK: - Local Sovereign Model Lifecycle
    public func refreshLocalModelStatusAsync() {
        Task.detached(priority: .utility) {
            let status = MycoMeshLocalModelVault.shared.discoverAndLoadLocalModel()
            await MainActor.run {
                var merged = status
                merged.totalCoPilotCycles = self.edgeModelStatus.totalCoPilotCycles
                merged.lastCycleTimestamp = self.edgeModelStatus.lastCycleTimestamp
                merged.lastInferenceDurationMs = self.edgeModelStatus.lastInferenceDurationMs
                self.edgeModelStatus = merged
                self.updateLocalNodeProfile()
            }
        }
    }

    public func importSovereignModel(from url: URL) {
        Task.detached(priority: .utility) {
            do {
                let status = try MycoMeshLocalModelVault.shared.importModel(from: url)
                await MainActor.run {
                    var merged = status
                    merged.totalCoPilotCycles = self.edgeModelStatus.totalCoPilotCycles
                    merged.lastCycleTimestamp = self.edgeModelStatus.lastCycleTimestamp
                    self.edgeModelStatus = merged
                    self.updateLocalNodeProfile()
                }
                await self.syncMeshWithPiCoordinator()
            } catch {
                await MainActor.run {
                    self.edgeModelStatus.lastError = error.localizedDescription
                }
            }
        }
    }

    public func clearImportedSovereignModel() {
        Task.detached(priority: .utility) {
            let status = MycoMeshLocalModelVault.shared.clearImportedModels()
            await MainActor.run {
                var merged = status
                merged.totalCoPilotCycles = self.edgeModelStatus.totalCoPilotCycles
                merged.lastCycleTimestamp = self.edgeModelStatus.lastCycleTimestamp
                self.edgeModelStatus = merged
                self.updateLocalNodeProfile()
            }
            await self.syncMeshWithPiCoordinator()
        }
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
            role = edgeModelStatus.isCoreMLReady
                ? "Kweekcam + CoreML Neural Engine"
                : "Kweekcam + Edge Co-Pilot Node"
        } else if isDedicatedCam {
            role = "Alleen Kweekcam (AI Uitgeschakeld)"
        } else if effectiveContrib {
            role = edgeModelStatus.isCoreMLReady
                ? "CoreML Edge Node + Monitor"
                : "Edge Co-Pilot Node + Monitor"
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
            thermalState: currentThermalStateLabel,
            modelStatus: effectiveContrib ? edgeModelStatus.engineModeLabel : "Viewer"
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
            isComputeContributor: true,
            modelStatus: "Adaptive Physics + Rule Anchor"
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

    // MARK: - Cluster Discovery, Pi Sync & Edge Co-Pilot Loop
    public func startPeriodicMeshDiscovery() {
        heartbeatTask?.cancel()
        heartbeatTask = Task { [weak self] in
            // Initial quick sync after launch
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            while !Task.isCancelled {
                guard let self else { break }
                await self.syncMeshWithPiCoordinator()
                if self.isPiMeshConnected,
                   self.isLocalComputeContributionEnabled,
                   !self.isThermallyThrottled,
                   self.isCoPilotActive,
                   Date().timeIntervalSince(self.lastAutoCoPilotRun) >= 120.0 {
                    await self.runEdgeCoPilotAnalysisCycle(force: false)
                }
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
            "thermal_state": local.thermalState,
            "model_status": local.modelStatus ?? "Edge Co-Pilot"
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
                    if let summary = decoded.copilot_summary {
                        self.copilotSummary = summary
                    }
                    if let remoteInsights = decoded.insights, !remoteInsights.isEmpty {
                        self.coPilotInsights = remoteInsights.map { $0.toModel() }
                    }
                    self.isPiMeshConnected = true
                    self.connectedPiHost = host
                    self.lastMeshHeartbeat = Date()
                    UserDefaults.standard.set(host, forKey: "mycolab_last_successful_hub_ip")
                    await fetchLatestPiContext(host: host, port: targetPort, session: session)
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

    private func fetchLatestPiContext(host: String, port: Int, session: URLSession) async {
        guard let url = URL(string: "http://\(host):\(port)/api/mesh/context") else { return }
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return }
            let ctx = try JSONDecoder().decode(PiMeshContextResponseDTO.self, from: data)
            if ctx.success {
                if let forecast = ctx.forecast { self.latestForecast = forecast }
                if let stats = ctx.stats { self.chamberStats = stats }
                if let summary = ctx.copilot_summary { self.copilotSummary = summary }
            }
        } catch {
            // Optional context refresh can silently fail without breaking mesh status
        }
    }

    // MARK: - On-Device Edge AI Co-Pilot Cycle (Protected for LiveKit Camera)
    public func runEdgeCoPilotAnalysisCycle(force: Bool = false) async {
        if !force {
            guard isLocalComputeContributionEnabled, !isThermallyThrottled, isCoPilotActive else { return }
        }
        guard !isRunningCoPilotCycle else { return }
        isRunningCoPilotCycle = true
        defer { isRunningCoPilotCycle = false }

        let targetHost = connectedPiHost ?? resolveCandidatePiHosts().first
        let targetPort = preferredPortOverride

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3.5
        config.timeoutIntervalForResource = 5.0
        let session = URLSession(configuration: config)

        var fetchedContext: PiMeshContextResponseDTO? = nil
        if let host = targetHost, let ctxURL = URL(string: "http://\(host):\(targetPort)/api/mesh/context") {
            if let (data, resp) = try? await session.data(from: ctxURL),
               let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                fetchedContext = try? JSONDecoder().decode(PiMeshContextResponseDTO.self, from: data)
            }
        }

        let forecast = fetchedContext?.forecast ?? latestForecast ?? MycoMeshForecastSnapshot()
        let stats = fetchedContext?.stats ?? chamberStats
        let recentExps = fetchedContext?.recent_experiences ?? []
        if let f = fetchedContext?.forecast { self.latestForecast = f }
        if let s = fetchedContext?.stats { self.chamberStats = s }
        if let sum = fetchedContext?.copilot_summary { self.copilotSummary = sum }

        let localNode = createLocalNodeProfile()

        // Execute inference at .utility priority off the MainActor so UI & LiveKit never drop frames
        let (evaluation, durationMs) = await Task.detached(priority: .utility) { () -> (MycoEdgeCoPilotEvaluation, Int) in
            let t0 = DispatchTime.now().uptimeNanoseconds
            let mlDelta = MycoMeshLocalModelVault.shared.predictHumidifierDeltaPct(
                humidityPct: forecast.humidityPct ?? stats.avgHumidityPct ?? 88.0,
                tempC: forecast.tempC ?? stats.avgTempC ?? 22.0,
                targetHumidityPct: forecast.targetHumidityPct,
                humidifierRatePctPerMin: stats.humidifierRatePctPerMin ?? 1.6,
                faeRatePctPerMin: stats.faeRatePctPerMin ?? -1.2
            )
            let eval = MycoEdgeAICoPilotEngine.evaluateChamber(
                forecast: forecast,
                stats: stats,
                recentExperiences: recentExps,
                coreMLPredictedDelta: mlDelta
            )
            let dtMs = max(1, Int((DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000))
            return (eval, dtMs)
        }.value

        let executedBy = "\(localNode.deviceName) (\(evaluation.engineTag))"
        self.lastAutoCoPilotRun = Date()
        self.edgeModelStatus.totalCoPilotCycles += 1
        self.edgeModelStatus.lastCycleTimestamp = self.lastAutoCoPilotRun
        self.edgeModelStatus.lastInferenceDurationMs = durationMs

        // Post real insight back to Pi Coordinator so all nodes share it
        var postedToPi = false
        if let host = targetHost, let postURL = URL(string: "http://\(host):\(targetPort)/api/mesh/insights") {
            let body: [String: Any] = [
                "title": evaluation.title,
                "ai_prediction": evaluation.aiPrediction,
                "rule_engine_action": evaluation.ruleEngineAction,
                "agreement_score_pct": evaluation.agreementScorePct,
                "executed_by_node": executedBy
            ]
            if let bodyData = try? JSONSerialization.data(withJSONObject: body) {
                var req = URLRequest(url: postURL)
                req.httpMethod = "POST"
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.httpBody = bodyData
                if let (respData, resp) = try? await session.data(for: req),
                   let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                   let decoded = try? JSONDecoder().decode(PiMeshInsightPostResponseDTO.self, from: respData),
                   decoded.success {
                    if let summary = decoded.copilot_summary { self.copilotSummary = summary }
                    if let insights = decoded.insights, !insights.isEmpty {
                        self.coPilotInsights = insights.map { $0.toModel() }
                    }
                    postedToPi = true
                }
            }
        }

        if !postedToPi {
            recordCoPilotInsight(
                title: evaluation.title,
                prediction: evaluation.aiPrediction,
                ruleAction: evaluation.ruleEngineAction,
                agreement: evaluation.agreementScorePct,
                node: executedBy
            )
        }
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
                    aiPrediction: "Kweekruimte-ervaringen worden op de Pi gelogd en door de Edge AI vergeleken.",
                    ruleEngineAction: "Pi Autopilot bewaakt temperatuur, RV, mist-lockout en FAE-ventilatie 24/7.",
                    agreementScorePct: 100,
                    executedByNode: "Raspberry Pi 3B Mainframe"
                )
            ]
        }
    }
}

// MARK: - 6. MESH CLUSTER HUD SHEET VIEW
public struct MycoMeshClusterHUDView: View {
    @ObservedObject var coordinator = MycoMeshAIComputeCoordinator.shared
    @EnvironmentObject var store: MycoStore
    @Environment(\.dismiss) private var dismiss

    @State private var showModelImporter: Bool = false
    @State private var showPhase2WarningAlert: Bool = false

    private static var supportedModelUTTypes: [UTType] {
        var types: [UTType] = [.item, .data]
        for ext in ["mlpackage", "mlmodelc", "mlmodel", "gguf"] {
            if let ut = UTType(filenameExtension: ext) {
                types.append(ut)
            }
        }
        return types
    }

    public init() {}

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    clusterOverviewBanner
                    deviceComputeContributionCard
                    pooledComputeCards
                    coPilotForecastCard
                    sovereignModelCard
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
            .fileImporter(
                isPresented: $showModelImporter,
                allowedContentTypes: Self.supportedModelUTTypes,
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let first = urls.first {
                    coordinator.importSovereignModel(from: first)
                }
            }
            .alert(
                store.t(nl: "Fase 2 nog niet vrijgegeven door validatie", en: "Phase 2 not yet validated"),
                isPresented: $showPhase2WarningAlert
            ) {
                Button(store.t(nl: "Begrepen (Blijf in Co-Pilot)", en: "Understood (Stay Co-Pilot)"), role: .cancel) {
                    coordinator.isAutonomousAISupremeActive = false
                }
                Button(store.t(nl: "Toch forceren (Experimental)", en: "Force Enable (Experimental)"), role: .destructive) {
                    coordinator.isAutonomousAISupremeActive = true
                }
            } message: {
                Text(store.t(
                    nl: "De Co-Pilot heeft minimaal 40 echte kweekevents, 10 gemeten effecten en >=88% overeenkomst nodig voordat AI zelfstandig mag schakelen. De Pi hardware-interlocks blijven altijd actief.",
                    en: "Co-Pilot recommends at least 40 chamber events, 10 outcome samples, and >=88% agreement before autonomous switching. Pi hardware interlocks always remain active."
                ))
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
                        Text(coordinator.isAutonomousAISupremeActive ? "FASE 2" : "FASE 1")
                            .font(.system(size: 9, weight: .black))
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(coordinator.isAutonomousAISupremeActive ? Color.green : Color.purple)
                            .cornerRadius(4)
                    }
                    Text(store.t(
                        nl: "Pi 3B als hoofdframe + Camera-iPhone voor Edge AI + Galaxy S6 Kiosk.",
                        en: "Pi 3B mainframe + Camera iPhone Edge AI + Galaxy S6 Kiosk."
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

    // MARK: - Live Co-Pilot Forecast & Agreement Card
    private var coPilotForecastCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "brain.head.profile")
                    .foregroundColor(Color.purple)
                Text(store.t(nl: "Co-Pilot Klimaatprognose", en: "Co-Pilot Climate Forecast"))
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
                Spacer()
                Text("\(coordinator.copilotSummary.avgAgreementScorePct)% " + store.t(nl: "match", en: "match"))
                    .font(.caption2.bold().monospaced())
                    .foregroundColor(coordinator.copilotSummary.avgAgreementScorePct >= 88 ? Color.green : MycoTheme.amber)
            }

            if let fc = coordinator.latestForecast {
                Text(store.t(nl: fc.reasonNl, en: fc.reasonEn))
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.92))

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.t(nl: "Verwachte Actie", en: "Expected Action"))
                            .font(.system(size: 10))
                            .foregroundColor(MycoTheme.textSecondary)
                        Text(fc.expectedAction)
                            .font(.caption.bold().monospaced())
                            .foregroundColor(Color.cyan)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.t(nl: "15m RV Prognose", en: "15m RH Forecast"))
                            .font(.system(size: 10))
                            .foregroundColor(MycoTheme.textSecondary)
                        Text(fc.predictedHumidity15mPct.map { String(format: "%.1f%%", $0) } ?? "—")
                            .font(.caption.bold().monospaced())
                            .foregroundColor(Color.green)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.t(nl: "Bevochtiging", en: "Mist Adv."))
                            .font(.system(size: 10))
                            .foregroundColor(MycoTheme.textSecondary)
                        Text("\(fc.recommendedHumidifierDurationMin) min")
                            .font(.caption.bold().monospaced())
                            .foregroundColor(Color.purple)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Text(store.t(
                    nl: "Verbind met de Pi Hub of start een directe Co-Pilot analyse om live tentvoorspellingen te zien.",
                    en: "Connect to the Pi Hub or run a Co-Pilot analysis to inspect live chamber predictions."
                ))
                .font(.caption)
                .foregroundColor(MycoTheme.textSecondary)
            }

            // Phase 2 Readiness Progress Bar
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(store.t(nl: "Fase 2 Gereedheid (Autonome AI)", en: "Phase 2 Readiness (Autonomous AI)"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(MycoTheme.textSecondary)
                    Spacer()
                    Text("\(coordinator.copilotSummary.phase2ReadinessPct)%")
                        .font(.system(size: 10, weight: .bold).monospaced())
                        .foregroundColor(coordinator.copilotSummary.readyForPhase2 ? Color.green : Color.purple)
                }
                ProgressView(value: Double(coordinator.copilotSummary.phase2ReadinessPct), total: 100.0)
                    .tint(coordinator.copilotSummary.readyForPhase2 ? Color.green : Color.purple)
            }

            Button {
                Task { await coordinator.runEdgeCoPilotAnalysisCycle(force: true) }
            } label: {
                HStack {
                    if coordinator.isRunningCoPilotCycle {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "play.circle.fill")
                    }
                    Text(store.t(nl: "Voer Co-Pilot Analyse Nu Uit", en: "Run Co-Pilot Analysis Now"))
                        .font(.caption.bold())
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(Color.purple.opacity(0.28))
                .foregroundColor(.white)
                .cornerRadius(9)
            }
            .disabled(coordinator.isRunningCoPilotCycle)
        }
        .padding(14)
        .background(MycoTheme.card)
        .cornerRadius(14)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.purple.opacity(0.25), lineWidth: 1)
        )
    }

    // MARK: - Sovereign Local Model Vault Card
    private var sovereignModelCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: coordinator.edgeModelStatus.isCoreMLReady ? "cpu" : "internaldrive.fill")
                    .foregroundColor(coordinator.edgeModelStatus.isCoreMLReady ? Color.green : Color.cyan)
                Text(store.t(nl: "Lokaal Sovereign AI Model", en: "Sovereign Local AI Model"))
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
                Spacer()
                if let ms = coordinator.edgeModelStatus.lastInferenceDurationMs {
                    Text("\(ms) ms")
                        .font(.caption2.monospaced())
                        .foregroundColor(Color.green)
                }
            }

            Text(coordinator.edgeModelStatus.engineModeLabel)
                .font(.caption.bold())
                .foregroundColor(coordinator.edgeModelStatus.isCoreMLReady ? Color.green : Color.cyan)

            if let name = coordinator.edgeModelStatus.importedModelName {
                HStack(spacing: 6) {
                    Text(name)
                        .font(.caption2.monospaced())
                        .foregroundColor(.white.opacity(0.85))
                    if let size = coordinator.edgeModelStatus.importedModelSizeMb, size > 0 {
                        Text(String(format: "(%.1f MB)", size))
                            .font(.caption2.monospaced())
                            .foregroundColor(MycoTheme.textSecondary)
                    }
                }
            } else {
                Text(store.t(
                    nl: "100% offline. Draait nu direct op tent-fysica; importeer optioneel een eigen .mlpackage/.mlmodelc of .gguf uit MeshAITraining/.",
                    en: "100% offline. Currently uses tent physics; optionally import your own .mlpackage/.mlmodelc or .gguf from MeshAITraining/."
                ))
                .font(.caption2)
                .foregroundColor(MycoTheme.textSecondary)
            }

            if let err = coordinator.edgeModelStatus.lastError {
                Text(err)
                    .font(.caption2)
                    .foregroundColor(MycoTheme.amber)
            }

            HStack(spacing: 8) {
                Button {
                    showModelImporter = true
                } label: {
                    Label(
                        store.t(nl: "Importeer Model", en: "Import Model"),
                        systemImage: "square.and.arrow.down"
                    )
                    .font(.caption.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(Color.cyan.opacity(0.2))
                    .foregroundColor(Color.cyan)
                    .cornerRadius(8)
                }

                if coordinator.edgeModelStatus.importedModelName != nil {
                    Button {
                        coordinator.clearImportedSovereignModel()
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.red.opacity(0.18))
                            .foregroundColor(MycoTheme.red)
                            .cornerRadius(8)
                    }
                }
            }
        }
        .padding(14)
        .background(MycoTheme.card)
        .cornerRadius(14)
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
                    Text(store.t(nl: "Gem. Bevochtiger", en: "Avg Humidifier"))
                        .font(.system(size: 10))
                        .foregroundColor(MycoTheme.textSecondary)
                    Text(coordinator.chamberStats.avgHumidifierDeltaPct.map { String(format: "%+.1f%% RV", $0) } ?? "—")
                        .font(.caption.bold().monospaced())
                        .foregroundColor(Color.green)
                    if let rate = coordinator.chamberStats.humidifierRatePctPerMin {
                        Text(String(format: "%+.1f%%/min", rate))
                            .font(.system(size: 9).monospaced())
                            .foregroundColor(MycoTheme.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 2) {
                    Text(store.t(nl: "Gem. FAE-daling", en: "Avg FAE Drop"))
                        .font(.system(size: 10))
                        .foregroundColor(MycoTheme.textSecondary)
                    Text(coordinator.chamberStats.avgFaeDeltaPct.map { String(format: "%+.1f%% RV", $0) } ?? "—")
                        .font(.caption.bold().monospaced())
                        .foregroundColor(Color.orange)
                    if let rate = coordinator.chamberStats.faeRatePctPerMin {
                        Text(String(format: "%+.1f%%/min", rate))
                            .font(.system(size: 9).monospaced())
                            .foregroundColor(MycoTheme.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 2) {
                    Text(store.t(nl: "Gem. VPD", en: "Avg VPD"))
                        .font(.system(size: 10))
                        .foregroundColor(MycoTheme.textSecondary)
                    Text(coordinator.chamberStats.avgVpdKpa.map { String(format: "%.2f kPa", $0) } ?? "—")
                        .font(.caption.bold().monospaced())
                        .foregroundColor(Color.cyan)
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
                Text(store.t(nl: "Architectuur: Co-Pilot Nu, Autonoom Zodra Bewezen", en: "Architecture: Co-Pilot Now, Autonomous When Proven"))
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
            }

            HStack(alignment: .top, spacing: 10) {
                Image(systemName: coordinator.isCoPilotActive ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(Color.green)
                    .font(.headline)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 3) {
                    Text(store.t(nl: "Fase 1: Regelsysteem + Edge Co-Pilot (Nu Actief)", en: "Phase 1: Rule Engine + Edge Co-Pilot (Active Now)"))
                        .font(.footnote.bold())
                        .foregroundColor(.white)
                    Text(store.t(
                        nl: "De Pi stuurt veilig op vaste regels; Edge AI voorspelt elke cyclus en scoort nauwkeurigheid op echte tentdata.",
                        en: "The Pi controls safely via rules while Edge AI predicts cycles and scores accuracy on real chamber data."
                    ))
                    .font(.caption2)
                    .foregroundColor(MycoTheme.textSecondary)
                }
            }
            .padding(10)
            .background(Color.green.opacity(0.08))
            .cornerRadius(10)

            HStack(alignment: .top, spacing: 10) {
                Image(systemName: coordinator.isAutonomousAISupremeActive ? "checkmark.circle.fill" : (coordinator.copilotSummary.readyForPhase2 ? "lock.open.fill" : "lock.fill"))
                    .foregroundColor(coordinator.isAutonomousAISupremeActive ? Color.purple : (coordinator.copilotSummary.readyForPhase2 ? Color.green : Color.gray))
                    .font(.headline)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 3) {
                    Toggle(isOn: Binding(
                        get: { coordinator.isAutonomousAISupremeActive },
                        set: { nextVal in
                            if nextVal && !coordinator.copilotSummary.readyForPhase2 {
                                showPhase2WarningAlert = true
                            } else {
                                coordinator.isAutonomousAISupremeActive = nextVal
                            }
                        }
                    )) {
                        Text(store.t(nl: "Fase 2: Autonome AI-Besturing", en: "Phase 2: Autonomous AI Control"))
                            .font(.footnote.bold())
                            .foregroundColor(coordinator.isAutonomousAISupremeActive ? .white : MycoTheme.textSecondary)
                    }
                    .tint(Color.purple)

                    Text(store.t(
                        nl: coordinator.copilotSummary.readyForPhase2
                            ? "Validatiedrempel behaald! AI mag binnen Pi-interlocks dynamische mist/FAE bijsturing voorstellen."
                            : "Verzamelt eerst voldoende kweekevents & >=88% overeenkomst. Pi hardware-interlocks blijven altijd als veiligheidsanker.",
                        en: coordinator.copilotSummary.readyForPhase2
                            ? "Validation threshold met! AI can propose dynamic mist/FAE adjustments within Pi safety interlocks."
                            : "Collects enough chamber events & >=88% agreement first. Pi hardware interlocks remain active as safety anchor."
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
                            .foregroundColor(insight.agreementScorePct > 88 ? Color.green : MycoTheme.amber)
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
