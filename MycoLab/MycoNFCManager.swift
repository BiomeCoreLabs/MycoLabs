//
//  MycoNFCManager.swift
//  MycoLab
//
//  Created for MycoLab Smart Mycological Ecosystem.
//  CoreNFC Universal Badge, Airlock Maintenance, Android Kiosk Unlock & Hardware Command System.
//

import SwiftUI
import CoreNFC
import Combine

// MARK: - NFC Payload Types
public enum MycoNFCPayloadType: String, Codable, CaseIterable {
    case generalBadge = "badge"           // Master Operator Keycard (iPhone + Android Access)
    case maintenance = "maintenance"      // Tent Airlock / Onderhoudsmodus
    case faeBoost = "fae"                 // Directe FAE afzuiging boost
    case mistBurst = "mist"               // Directe bevochtiging mist burst
    case lightToggle = "light"            // Kweeklamp / inspectielicht schakelen
    case batchTag = "batch"               // Substraatpot / Grain Jar / Monotub tag
    
    public var localizedTitle: String {
        switch self {
        case .generalBadge: return "Generale Lab Pas (iPhone + Android)"
        case .maintenance: return "Tent Onderhoud / Airlock Sticker"
        case .faeBoost: return "Directe FAE Ventilatie Boost"
        case .mistBurst: return "Directe Mist / Bevochtiging Burst"
        case .lightToggle: return "Kweeklamp / Inspectielicht Schakelen"
        case .batchTag: return "Substraatpot / Monotub Label"
        }
    }
    
    public var icon: String {
        switch self {
        case .generalBadge: return "person.text.rectangle.fill"
        case .maintenance: return "tent.fill"
        case .faeBoost: return "wind"
        case .mistBurst: return "humidity.fill"
        case .lightToggle: return "lightbulb.fill"
        case .batchTag: return "tray.2.fill"
        }
    }
}

// MARK: - NFC Universal Payload Model
public struct MycoNFCPayload: Codable {
    public var type: MycoNFCPayloadType
    public var id: String?
    public var badgeToken: String
    public var operatorName: String?
    public var operatorRole: String?
    public var batchId: String?
    public var extra: String?
    
    public static func generateShortToken(length: Int = 12) -> String {
        let chars = Array("abcdefghjkmnpqrstuvwxyzABCDEFGHJKMNPQRSTUVWXYZ23456789")
        return String((0..<length).map { _ in chars.randomElement()! })
    }
    
    public init(
        type: MycoNFCPayloadType,
        id: String? = nil,
        badgeToken: String? = nil,
        operatorName: String? = nil,
        operatorRole: String? = nil,
        batchId: String? = nil,
        extra: String? = nil
    ) {
        self.type = type
        self.id = id ?? UUID().uuidString
        self.badgeToken = (badgeToken?.isEmpty == false) ? badgeToken! : Self.generateShortToken()
        self.operatorName = operatorName
        self.operatorRole = operatorRole
        self.batchId = batchId
        self.extra = extra
    }
    
    enum CodingKeys: String, CodingKey {
        case type, id, badgeToken, operatorName, operatorRole, batchId, extra
    }
    
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.type = try c.decode(MycoNFCPayloadType.self, forKey: .type)
        self.id = try c.decodeIfPresent(String.self, forKey: .id)
        self.badgeToken = try c.decodeIfPresent(String.self, forKey: .badgeToken) ?? Self.generateShortToken()
        self.operatorName = try c.decodeIfPresent(String.self, forKey: .operatorName)
        self.operatorRole = try c.decodeIfPresent(String.self, forKey: .operatorRole)
        self.batchId = try c.decodeIfPresent(String.self, forKey: .batchId)
        self.extra = try c.decodeIfPresent(String.self, forKey: .extra)
    }
    
    /// Compacte Pi HTTP URL voor universele herkenning op Android (WallPanel / Chrome) én iPhone
    public func toPiTapURI(host: String, port: Int) -> String {
        let safeHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        return "http://\(safeHost):\(port)/nfc/tap?t=\(badgeToken)&a=\(type.rawValue)"
    }
    
    /// Converteer naar native MycoLab URI
    public func toUniversalURI() -> String {
        var comps = URLComponents()
        comps.scheme = "mycolab"
        comps.host = "nfc"
        comps.path = "/\(type.rawValue)"
        
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "type", value: type.rawValue),
            URLQueryItem(name: "t", value: badgeToken),
            URLQueryItem(name: "id", value: id ?? "")
        ]
        if let op = operatorName, !op.isEmpty {
            queryItems.append(URLQueryItem(name: "name", value: op))
        }
        if let role = operatorRole, !role.isEmpty {
            queryItems.append(URLQueryItem(name: "role", value: role))
        }
        if let bId = batchId, !bId.isEmpty {
            queryItems.append(URLQueryItem(name: "batch", value: bId))
        }
        if let ex = extra, !ex.isEmpty {
            queryItems.append(URLQueryItem(name: "extra", value: ex))
        }
        comps.queryItems = queryItems
        return comps.string ?? "mycolab://nfc/\(type.rawValue)"
    }
    
    /// Parseer universele Pi HTTP URL, native mycolab:// URI, JSON of tekst
    public static func parse(from rawString: String) -> MycoNFCPayload? {
        let clean = rawString.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // 1. Probeer als JSON
        if clean.hasPrefix("{") && clean.hasSuffix("}"),
           let data = clean.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(MycoNFCPayload.self, from: data) {
            return decoded
        }
        
        // 2. Probeer als Pi HTTP Tap URL: http://192.168.x.x:8088/nfc/tap?t=abc&a=badge
        let lower = clean.lowercased()
        if (lower.hasPrefix("http://") || lower.hasPrefix("https://")),
           lower.contains("/nfc/tap"),
           let comps = URLComponents(string: clean) {
            let token = comps.queryItems?.first(where: { $0.name == "t" || $0.name == "token" })?.value ?? ""
            let actRaw = comps.queryItems?.first(where: { $0.name == "a" || $0.name == "type" })?.value ?? "badge"
            let resolvedType = MycoNFCPayloadType(rawValue: actRaw) ?? .generalBadge
            
            let cached = MycoNFCManager.lookupCachedPayload(forToken: token)
            let name = comps.queryItems?.first(where: { $0.name == "name" })?.value ?? cached?.operatorName
            let role = comps.queryItems?.first(where: { $0.name == "role" })?.value ?? cached?.operatorRole
            let batch = comps.queryItems?.first(where: { $0.name == "batch" })?.value ?? cached?.batchId
            
            return MycoNFCPayload(
                type: resolvedType,
                id: cached?.id,
                badgeToken: token.isEmpty ? nil : token,
                operatorName: name,
                operatorRole: role,
                batchId: batch
            )
        }
        
        // 3. Probeer als Universal URI: mycolab://nfc/badge?name=Jorit&role=Hoofd+Mycoloog
        if lower.hasPrefix("mycolab://") {
            guard let comps = URLComponents(string: clean) else { return nil }
            let path = comps.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let typeParam = comps.queryItems?.first(where: { $0.name == "type" })?.value ?? path
            guard let type = MycoNFCPayloadType(rawValue: typeParam) else { return nil }
            
            let id = comps.queryItems?.first(where: { $0.name == "id" })?.value
            let token = comps.queryItems?.first(where: { $0.name == "t" || $0.name == "token" })?.value
            let name = comps.queryItems?.first(where: { $0.name == "name" })?.value
            let role = comps.queryItems?.first(where: { $0.name == "role" })?.value
            let batch = comps.queryItems?.first(where: { $0.name == "batch" })?.value
            let extra = comps.queryItems?.first(where: { $0.name == "extra" })?.value
            
            return MycoNFCPayload(
                type: type,
                id: id,
                badgeToken: token,
                operatorName: name,
                operatorRole: role,
                batchId: batch,
                extra: extra
            )
        }
        
        // 4. Fallback: simpele tekst matching
        if lower.contains("maintenance") || lower.contains("onderhoud") || lower.contains("airlock") {
            return MycoNFCPayload(type: .maintenance)
        } else if lower.contains("fae") || lower.contains("ventil") {
            return MycoNFCPayload(type: .faeBoost)
        } else if lower.contains("mist") || lower.contains("bevocht") {
            return MycoNFCPayload(type: .mistBurst)
        }
        
        return nil
    }
}

// MARK: - Operator Lab Badge Model
public struct MycoLabBadge: Identifiable, Codable {
    public var id: UUID
    public var badgeCode: String
    public var operatorName: String
    public var operatorRole: String
    public var permissionLevel: String
    public var lastScanned: Date
    public var totalScans: Int
    
    public init(
        id: UUID = UUID(),
        badgeCode: String = "MYCO-" + String(Int.random(in: 1000...9999)),
        operatorName: String = "Jorit",
        operatorRole: String = "Hoofd Mycoloog / Lab Master",
        permissionLevel: String = "Master / Admin",
        lastScanned: Date = Date(),
        totalScans: Int = 1
    ) {
        self.id = id
        self.badgeCode = badgeCode
        self.operatorName = operatorName
        self.operatorRole = operatorRole
        self.permissionLevel = permissionLevel
        self.lastScanned = lastScanned
        self.totalScans = totalScans
    }
}

// MARK: - CoreNFC Manager
@MainActor
public class MycoNFCManager: NSObject, ObservableObject {
    public static let shared = MycoNFCManager()
    
    private static let cachedBadgesDefaultsKey = "mycolab_nfc_registered_badges_v1"
    private static let piLanIPDefaultsKey = "mycolab_nfc_pi_lan_ip_v1"
    
    // Status & States
    @Published public var isSupported: Bool = false
    @Published public var isSessionActive: Bool = false
    @Published public var isWritingMode: Bool = false
    @Published public var lastStatusMessage: String = ""
    @Published public var lastWriteSucceeded: Bool? = nil
    @Published public var piSyncStatusMessage: String = ""
    @Published public var registeredBadges: [MycoNFCPayload] = []
    
    // Badge & Scanned Payload
    @Published public var lastScannedBadge: MycoLabBadge? = nil
    @Published public var lastScannedPayload: MycoNFCPayload? = nil
    @Published public var showBadgeModal: Bool = false
    @Published public var showProgrammerModal: Bool = false
    
    // Tent Onderhoudsmodus (Airlock State)
    @Published public var isTentMaintenanceMode: Bool = false
    @Published public var maintenanceStartedAt: Date? = nil
    
    // NFC Session (CoreNFC) - thread-safe snapshots voor delegate callbacks
    private var ndefSession: NFCNDEFReaderSession?
    nonisolated(unsafe) private var activeWriteModeFlag: Bool = false
    nonisolated(unsafe) private var activeWritePayloadSnapshot: MycoNFCPayload? = nil
    nonisolated(unsafe) private var activePiTapURISnapshot: String? = nil
    
    override private init() {
        super.init()
        #if targetEnvironment(simulator)
        self.isSupported = false
        #else
        self.isSupported = NFCNDEFReaderSession.readingAvailable
        #endif
        
        loadDefaultBadge()
        loadRegisteredBadgesCache()
    }
    
    private func loadDefaultBadge() {
        let savedName = UserDefaults.standard.string(forKey: "mycolab_nfc_operator_name") ?? "Jorit"
        let savedRole = UserDefaults.standard.string(forKey: "mycolab_nfc_operator_role") ?? "Hoofd Mycoloog / Lab Director"
        self.lastScannedBadge = MycoLabBadge(
            operatorName: savedName,
            operatorRole: savedRole
        )
    }
    
    private func loadRegisteredBadgesCache() {
        if let data = UserDefaults.standard.data(forKey: Self.cachedBadgesDefaultsKey),
           let decoded = try? JSONDecoder().decode([MycoNFCPayload].self, from: data) {
            self.registeredBadges = decoded
        }
    }
    
    private func saveBadgeLocally(_ payload: MycoNFCPayload) {
        var list = registeredBadges.filter { $0.badgeToken != payload.badgeToken }
        list.insert(payload, at: 0)
        if list.count > 25 { list = Array(list.prefix(25)) }
        self.registeredBadges = list
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: Self.cachedBadgesDefaultsKey)
        }
    }
    
    nonisolated public static func lookupCachedPayload(forToken token: String) -> MycoNFCPayload? {
        guard !token.isEmpty,
              let data = UserDefaults.standard.data(forKey: cachedBadgesDefaultsKey),
              let decoded = try? JSONDecoder().decode([MycoNFCPayload].self, from: data) else {
            return nil
        }
        return decoded.first(where: { $0.badgeToken == token })
    }
    
    /// Kiest bij voorkeur een numeriek LAN IPv4 (nodig voor Android 7.0 Galaxy S6 die geen .local mDNS ondersteunt)
    public func preferredPiHostAndPort(store: MycoStore?) -> (host: String, port: Int) {
        let port = store?.db.environmentConfig.effectivePiHubPort ?? 8088
        if let savedLan = UserDefaults.standard.string(forKey: Self.piLanIPDefaultsKey),
           !savedLan.isEmpty,
           !savedLan.hasSuffix(".local") {
            return (savedLan, port)
        }
        if let candidates = store?.candidatePiHubIPs {
            if let ipv4 = candidates.first(where: { ip in
                let parts = ip.split(separator: ".")
                return parts.count == 4 && parts.allSatisfy { Int($0) != nil }
            }) {
                return (ipv4, port)
            }
            if let first = candidates.first, !first.isEmpty {
                return (first, port)
            }
        }
        return (store?.db.environmentConfig.effectivePiHubIP ?? "192.168.50.115", port)
    }
    
    public func openBadgeHUDManually() {
        self.showBadgeModal = true
    }
    
    // MARK: - Scan Session (Lezen)
    public func startScanning(fallbackToHUD: Bool = true) {
        #if targetEnvironment(simulator)
        simulateScan(payload: MycoNFCPayload(
            type: .generalBadge,
            operatorName: "Jorit (Simulator)",
            operatorRole: "Hoofd Mycoloog / Lab Master"
        ))
        return
        #endif
        
        guard NFCNDEFReaderSession.readingAvailable else {
            self.isSupported = false
            self.lastStatusMessage = "NFC-lezer niet beschikbaar — Lab Pas & Airlock HUD geopend."
            if fallbackToHUD {
                self.showBadgeModal = true
            }
            return
        }
        
        self.isSupported = true
        self.isWritingMode = false
        self.activeWriteModeFlag = false
        self.activeWritePayloadSnapshot = nil
        self.activePiTapURISnapshot = nil
        self.isSessionActive = true
        self.lastStatusMessage = ""
        
        ndefSession?.invalidate()
        ndefSession = NFCNDEFReaderSession(
            delegate: self,
            queue: nil,
            invalidateAfterFirstRead: true
        )
        ndefSession?.alertMessage = "Houd de bovenkant van je iPhone bij de MycoLab NFC Pas of Sticker..."
        ndefSession?.begin()
    }
    
    // MARK: - Write Session (Programmeren voor iPhone + Android)
    public func startWriting(payload: MycoNFCPayload, store: MycoStore? = nil) {
        saveBadgeLocally(payload)
        let endpoint = preferredPiHostAndPort(store: store)
        let piTapURL = payload.toPiTapURI(host: endpoint.host, port: endpoint.port)
        
        // Registreer badge-token op de Raspberry Pi zodat Android meteen toegang krijgt bij scannen
        Task {
            await self.registerBadgeOnPiHub(payload: payload, store: store)
        }
        
        #if targetEnvironment(simulator)
        self.lastWriteSucceeded = true
        self.lastStatusMessage = "✅ Simulator: Tag geprogrammeerd + aangemeld bij Pi (\(endpoint.host))."
        self.lastScannedPayload = payload
        self.playHaptic(.success)
        return
        #endif
        
        guard NFCNDEFReaderSession.readingAvailable else {
            self.isSupported = false
            self.lastWriteSucceeded = false
            self.lastStatusMessage = "⚠️ CoreNFC schrijven niet beschikbaar op dit apparaat. Badge wel geregistreerd op Pi."
            self.playHaptic(.error)
            return
        }
        
        self.isSupported = true
        self.isWritingMode = true
        self.lastWriteSucceeded = nil
        self.lastStatusMessage = "Houd nu een NFC kaart of sticker tegen de bovenkant van je iPhone..."
        
        self.activeWriteModeFlag = true
        self.activeWritePayloadSnapshot = payload
        self.activePiTapURISnapshot = piTapURL
        self.isSessionActive = true
        
        ndefSession?.invalidate()
        ndefSession = NFCNDEFReaderSession(
            delegate: self,
            queue: nil,
            invalidateAfterFirstRead: false
        )
        ndefSession?.alertMessage = "Houd je NFC sticker of pas tegen de bovenkant van je iPhone (werkt daarna op iPhone & Android)..."
        ndefSession?.begin()
    }
    
    // MARK: - Pi Hub Koppeling (Android Cleanroom Toegang & Airlock Sync)
    @discardableResult
    public func registerBadgeOnPiHub(payload: MycoNFCPayload, store: MycoStore?) async -> Bool {
        let port = store?.db.environmentConfig.effectivePiHubPort ?? 8088
        var hosts = store?.candidatePiHubIPs ?? []
        if let savedLan = UserDefaults.standard.string(forKey: Self.piLanIPDefaultsKey), !savedLan.isEmpty, !hosts.contains(savedLan) {
            hosts.insert(savedLan, at: 0)
        }
        if hosts.isEmpty { hosts = ["192.168.50.115", "pi-lab.local"] }
        
        let bodyDict: [String: Any] = [
            "token": payload.badgeToken,
            "badge_id": payload.id ?? payload.badgeToken,
            "type": payload.type.rawValue,
            "operator_name": payload.operatorName ?? "Jorit",
            "operator_role": payload.operatorRole ?? "Hoofd Mycoloog",
            "batch_id": payload.batchId ?? NSNull()
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: bodyDict) else { return false }
        
        for ip in hosts {
            guard let url = URL(string: "http://\(ip):\(port)/api/app/nfc_register") else { continue }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("MycoLab-iOS", forHTTPHeaderField: "User-Agent")
            req.timeoutInterval = 3.5
            req.httpBody = body
            
            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                if let http = resp as? HTTPURLResponse, http.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   (json["success"] as? Bool) == true {
                    if let lanIP = json["lan_ip"] as? String, !lanIP.isEmpty {
                        UserDefaults.standard.set(lanIP, forKey: Self.piLanIPDefaultsKey)
                    }
                    self.piSyncStatusMessage = "Gekoppeld met Pi Hub (\(ip)) — Android klaar"
                    store?.recordHubEndpointSuccess(ip: ip)
                    return true
                }
            } catch {
                continue
            }
        }
        self.piSyncStatusMessage = "Lokaal opgeslagen (Pi Hub offline)"
        return false
    }
    
    @discardableResult
    public func unlockAndroidKiosk(store: MycoStore?) async -> Bool {
        let port = store?.db.environmentConfig.effectivePiHubPort ?? 8088
        var hosts = store?.candidatePiHubIPs ?? []
        if hosts.isEmpty { hosts = ["192.168.50.115", "pi-lab.local"] }
        
        let bodyDict: [String: Any] = [
            "operator_name": lastScannedBadge?.operatorName ?? "Jorit",
            "operator_role": lastScannedBadge?.operatorRole ?? "Hoofd Mycoloog"
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: bodyDict) else { return false }
        
        for ip in hosts {
            guard let url = URL(string: "http://\(ip):\(port)/api/app/nfc_unlock_kiosk") else { continue }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("MycoLab-iOS", forHTTPHeaderField: "User-Agent")
            req.timeoutInterval = 3.0
            req.httpBody = body
            
            do {
                let (_, resp) = try await URLSession.shared.data(for: req)
                if let http = resp as? HTTPURLResponse, http.statusCode == 200 {
                    playHaptic(.success)
                    return true
                }
            } catch {
                continue
            }
        }
        return false
    }
    
    private func syncMaintenanceToPi(active: Bool, store: MycoStore) {
        let port = store.db.environmentConfig.effectivePiHubPort
        let hosts = store.candidatePiHubIPs
        guard let body = try? JSONSerialization.data(withJSONObject: ["active": active, "minutes": 15]) else { return }
        
        Task {
            for ip in hosts {
                guard let url = URL(string: "http://\(ip):\(port)/api/maintenance") else { continue }
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.setValue("MycoLab-iOS", forHTTPHeaderField: "User-Agent")
                req.timeoutInterval = 3.0
                req.httpBody = body
                do {
                    let (_, resp) = try await URLSession.shared.data(for: req)
                    if let http = resp as? HTTPURLResponse, http.statusCode == 200 {
                        return
                    }
                } catch {
                    continue
                }
            }
        }
    }
    
    // MARK: - Tent Onderhoudsmodus (Airlock Toggle)
    func toggleMaintenanceMode(store: MycoStore) {
        isTentMaintenanceMode.toggle()
        let now = Date()
        
        if isTentMaintenanceMode {
            maintenanceStartedAt = now
            
            for hum in store.db.smartDevices.filter({ $0.deviceType == "Humidifier" && $0.isOn }) {
                store.setSmartDeviceState(id: hum.id, isOn: false, trigger: "NFC Airlock: Onderhoudsmodus AAN")
            }
            
            for fan in store.db.smartDevices.filter({ $0.deviceType == "ExhaustFan" && $0.isOn }) {
                store.setSmartDeviceState(id: fan.id, isOn: false, trigger: "NFC Airlock: Onderhoudsmodus AAN")
            }
            
            for light in store.db.smartDevices.filter({ $0.deviceType == "Light" || $0.name.localizedCaseInsensitiveContains("lamp") }) {
                if !light.isOn {
                    store.setSmartDeviceState(id: light.id, isOn: true, trigger: "NFC Airlock: Inspectielicht AAN")
                }
            }
            
            let opName = lastScannedBadge?.operatorName ?? "Operator"
            store.db.environmentConfig.lastAutopilotLogMessage = "🧰 Onderhoudsmodus ACTIEF (\(opName)): Mist/afzuiging gepauzeerd, inspectielicht aan."
            store.db.environmentConfig.lastAutopilotLogTime = now
            store.save()
            syncMaintenanceToPi(active: true, store: store)
            playHaptic(.heavy)
        } else {
            maintenanceStartedAt = nil
            
            if let fan = store.db.smartDevices.first(where: { $0.deviceType == "ExhaustFan" }) {
                store.setSmartDeviceState(id: fan.id, isOn: true, trigger: "NFC Airlock: Zuivering na tentonderhoud")
                DispatchQueue.main.asyncAfter(deadline: .now() + 60.0) {
                    store.setSmartDeviceState(id: fan.id, isOn: false, trigger: "NFC Airlock: Zuivering voltooid")
                }
            }
            
            let opName = lastScannedBadge?.operatorName ?? "Operator"
            store.db.environmentConfig.lastAutopilotLogMessage = "✅ Onderhoudsmodus BEËINDIGD (\(opName)): Schema en sensortrackers hervat."
            store.db.environmentConfig.lastAutopilotLogTime = now
            store.save()
            syncMaintenanceToPi(active: false, store: store)
            playHaptic(.success)
        }
    }
    
    // MARK: - Direct Action Execution
    func triggerFaeBoost(store: MycoStore, minutes: Int = 3) {
        if let fan = store.db.smartDevices.first(where: { $0.deviceType == "ExhaustFan" }) {
            store.setSmartDeviceState(id: fan.id, isOn: true, trigger: "NFC Badge: Snelle FAE Boost (\(minutes)m)")
            store.db.environmentConfig.lastAutopilotLogMessage = "💨 NFC Commando: FAE Ventilatie Boost gestart (\(minutes) minuten)"
            store.db.environmentConfig.lastAutopilotLogTime = Date()
            store.save()
            
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(minutes * 60)) {
                store.setSmartDeviceState(id: fan.id, isOn: false, trigger: "NFC Badge: FAE Boost voltooid")
            }
            playHaptic(.medium)
        }
    }
    
    func triggerMistBurst(store: MycoStore, seconds: Int = 90) {
        if let hum = store.db.smartDevices.first(where: { $0.deviceType == "Humidifier" }) {
            store.setSmartDeviceState(id: hum.id, isOn: true, trigger: "NFC Badge: Snelle Mist Burst (\(seconds)s)")
            store.db.environmentConfig.lastAutopilotLogMessage = "🌫️ NFC Commando: Handmatige nevelboost gestart (\(seconds) seconden)"
            store.db.environmentConfig.lastAutopilotLogTime = Date()
            store.save()
            
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(seconds)) {
                store.setSmartDeviceState(id: hum.id, isOn: false, trigger: "NFC Badge: Mist Burst voltooid")
            }
            playHaptic(.medium)
        }
    }
    
    func triggerLightToggle(store: MycoStore) {
        if let light = store.db.smartDevices.first(where: { $0.deviceType == "Light" || $0.name.localizedCaseInsensitiveContains("lamp") }) {
            let target = !light.isOn
            store.setSmartDeviceState(id: light.id, isOn: target, trigger: "NFC Badge: Kweeklamp handmatig")
            store.db.environmentConfig.lastAutopilotLogMessage = "💡 NFC Commando: Kweeklamp \(target ? "ingeschakeld" : "uitgeschakeld")"
            store.db.environmentConfig.lastAutopilotLogTime = Date()
            store.save()
            playHaptic(.light)
        }
    }
    
    // MARK: - Simulation Helper
    public func simulateScan(payload: MycoNFCPayload) {
        processScannedPayload(payload)
    }
    
    fileprivate func processScannedPayload(_ payload: MycoNFCPayload) {
        self.lastScannedPayload = payload
        let now = Date()
        
        let opName = payload.operatorName ?? "Jorit"
        let opRole = payload.operatorRole ?? "Hoofd Mycoloog / Lab Master"
        
        var badge = lastScannedBadge ?? MycoLabBadge()
        badge.operatorName = opName
        badge.operatorRole = opRole
        badge.lastScanned = now
        badge.totalScans += 1
        self.lastScannedBadge = badge
        
        playHaptic(.success)
        self.showBadgeModal = true
    }
    
    fileprivate func playHaptic(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(type)
    }
    
    fileprivate func playHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.impactOccurred()
    }
}

// MARK: - NFCNDEFReaderSessionDelegate
extension MycoNFCManager: NFCNDEFReaderSessionDelegate {
    nonisolated public func readerSessionDidBecomeActive(_ session: NFCNDEFReaderSession) {
        // Sessie actief
    }
    
    nonisolated public func readerSession(_ session: NFCNDEFReaderSession, didInvalidateWithError error: Error) {
        let nsError = error as NSError
        let isUserCancel = nsError.code == NFCReaderError.readerSessionInvalidationErrorUserCanceled.rawValue
        let isFirstRead = nsError.code == NFCReaderError.readerSessionInvalidationErrorFirstNDEFTagRead.rawValue
        let errDesc = error.localizedDescription
        
        Task { @MainActor in
            self.isSessionActive = false
            self.activeWriteModeFlag = false
            if !isUserCancel && !isFirstRead {
                self.lastStatusMessage = "NFC sessie beëindigd: \(errDesc)"
                if self.isWritingMode {
                    self.lastWriteSucceeded = false
                }
            }
            self.isWritingMode = false
        }
    }
    
    nonisolated public func readerSession(_ session: NFCNDEFReaderSession, didDetectNDEFs messages: [NFCNDEFMessage]) {
        guard !activeWriteModeFlag else { return }
        handleReadNDEFMessages(messages, session: session)
    }
    
    nonisolated private func handleReadNDEFMessages(_ messages: [NFCNDEFMessage], session: NFCNDEFReaderSession) {
        for message in messages {
            var fallbackPayload: MycoNFCPayload? = nil
            for record in message.records {
                if let uri = record.wellKnownTypeURIPayload()?.absoluteString,
                   let payload = MycoNFCPayload.parse(from: uri) {
                    if uri.lowercased().hasPrefix("mycolab://") {
                        session.alertMessage = "MycoLab NFC Pas Herkend! 🟢"
                        session.invalidate()
                        Task { @MainActor in
                            self.processScannedPayload(payload)
                        }
                        return
                    } else if fallbackPayload == nil {
                        fallbackPayload = payload
                    }
                }
                
                let textPayload = record.wellKnownTypeTextPayload()
                if let text = textPayload.0,
                   let payload = MycoNFCPayload.parse(from: text) {
                    if fallbackPayload == nil {
                        fallbackPayload = payload
                    }
                }
            }
            if let found = fallbackPayload {
                session.alertMessage = "MycoLab NFC Pas Herkend! 🟢"
                session.invalidate()
                Task { @MainActor in
                    self.processScannedPayload(found)
                }
                return
            }
        }
        
        session.alertMessage = "NFC Tag Herkend! 🟢"
        session.invalidate()
        Task { @MainActor in
            self.processScannedPayload(MycoNFCPayload(
                type: .generalBadge,
                operatorName: "Lab Bezoeker",
                operatorRole: "NFC Gastpas"
            ))
        }
    }
    
    nonisolated public func readerSession(_ session: NFCNDEFReaderSession, didDetect tags: [NFCNDEFTag]) {
        if !activeWriteModeFlag {
            guard let first = tags.first else {
                session.invalidate(errorMessage: "Geen NFC tag gevonden.")
                return
            }
            session.connect(to: first) { error in
                if let error = error {
                    session.invalidate(errorMessage: "Verbinden mislukt: \(error.localizedDescription)")
                    return
                }
                first.queryNDEFStatus { status, _, statusErr in
                    if let statusErr = statusErr {
                        session.invalidate(errorMessage: "Statusfout: \(statusErr.localizedDescription)")
                        return
                    }
                    if status == .notSupported {
                        session.invalidate(errorMessage: "Deze tag ondersteunt geen NDEF.")
                        return
                    }
                    first.readNDEF { msg, readErr in
                        if let msg = msg {
                            self.handleReadNDEFMessages([msg], session: session)
                        } else if let readErr = readErr {
                            session.invalidate(errorMessage: "Lege of onleesbare tag (\(readErr.localizedDescription)). Programmeer hem eerst via NFC Studio.")
                        } else {
                            session.invalidate(errorMessage: "Lege NFC tag — programmeer hem eerst via NFC Studio.")
                        }
                    }
                }
            }
            return
        }
        
        guard let payload = activeWritePayloadSnapshot else {
            session.invalidate(errorMessage: "Geen programmeerdata geselecteerd.")
            return
        }
        
        guard tags.count == 1, let tag = tags.first else {
            session.alertMessage = "Meerdere NFC tags tegelijk gedetecteerd. Houd 1 tag bij de telefoon."
            return
        }
        
        let piTapURI = activePiTapURISnapshot
        
        session.connect(to: tag) { [weak self] (error: Error?) in
            guard let self = self else { return }
            if let error = error {
                session.invalidate(errorMessage: "Verbindingsfout: \(error.localizedDescription)")
                return
            }
            
            tag.queryNDEFStatus { (status: NFCNDEFStatus, capacity: Int, error: Error?) in
                if let error = error {
                    session.invalidate(errorMessage: "Statusfout: \(error.localizedDescription)")
                    return
                }
                
                switch status {
                case .notSupported:
                    session.invalidate(errorMessage: "Deze tag ondersteunt geen NDEF.")
                case .readOnly:
                    session.invalidate(errorMessage: "Deze tag is beveiligd tegen schrijven (alleen-lezen).")
                case .readWrite:
                    // Record 1: Android & Pi HTTP URL (werkt out-of-the-box op Galaxy S6 + WallPanel!)
                    // Record 2: Native mycolab:// URI voor rijke iOS offline metadata
                    var records: [NFCNDEFPayload] = []
                    if let piStr = piTapURI, let piRec = NFCNDEFPayload.wellKnownTypeURIPayload(string: piStr) {
                        records.append(piRec)
                    }
                    if let iosRec = NFCNDEFPayload.wellKnownTypeURIPayload(string: payload.toUniversalURI()) {
                        records.append(iosRec)
                    }
                    
                    guard !records.isEmpty else {
                        session.invalidate(errorMessage: "Fout bij opmaken NDEF record.")
                        return
                    }
                    
                    var ndefMessage = NFCNDEFMessage(records: records)
                    if ndefMessage.length > capacity && records.count > 1 {
                        ndefMessage = NFCNDEFMessage(records: [records[0]])
                    }
                    
                    if ndefMessage.length > capacity {
                        session.invalidate(errorMessage: "Tag geheugen te klein (\(capacity) bytes, nodig: \(ndefMessage.length) bytes).")
                        return
                    }
                    
                    tag.writeNDEF(ndefMessage) { (writeError: Error?) in
                        if let writeError = writeError {
                            session.invalidate(errorMessage: "Schrijven mislukt: \(writeError.localizedDescription)")
                        } else {
                            session.alertMessage = "✅ Geprogrammeerd voor iPhone & Android!"
                            session.invalidate()
                            Task { @MainActor in
                                self.isWritingMode = false
                                self.activeWriteModeFlag = false
                                self.activeWritePayloadSnapshot = nil
                                self.lastWriteSucceeded = true
                                self.lastStatusMessage = "✅ NFC Tag geprogrammeerd als \(payload.type.localizedTitle) (iPhone & Android klaar)!"
                                self.playHaptic(.success)
                            }
                        }
                    }
                @unknown default:
                    session.invalidate(errorMessage: "Onbekende tag status.")
                }
            }
        }
    }
}
