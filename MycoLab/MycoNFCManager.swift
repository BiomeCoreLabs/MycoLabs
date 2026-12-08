//
//  MycoNFCManager.swift
//  MycoLab
//
//  Created for MycoLab Smart Mycological Ecosystem.
//  CoreNFC Universal Badge, Airlock Maintenance, Android Kiosk Unlock & Hardware Command System.
//

import SwiftUI
@preconcurrency import CoreNFC
import Combine

// MARK: - NFC Payload Types
nonisolated public enum MycoNFCPayloadType: String, Codable, CaseIterable, Sendable {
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
nonisolated public struct MycoNFCPayload: Codable, Sendable {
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

// MARK: - NFC Studio Models ("NFC Tools" Functionaliteit)
nonisolated public enum MycoNFCRecordKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case mycoLabPass = "MycoLab Pas / Commando"
    case url = "URL / Website"
    case text = "Tekst"
    case wifi = "Wi-Fi Netwerk"
    case mime = "MIME / JSON"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .mycoLabPass: return "person.text.rectangle.fill"
        case .url: return "link"
        case .text: return "text.alignleft"
        case .wifi: return "wifi"
        case .mime: return "doc.text.fill"
        }
    }
}

nonisolated public struct MycoNFCWritableRecord: Identifiable, Sendable {
    public let id: UUID
    public var kind: MycoNFCRecordKind
    public var primaryValue: String
    public var secondaryValue: String
    public var payload: MycoNFCPayload?

    public init(
        id: UUID = UUID(),
        kind: MycoNFCRecordKind,
        primaryValue: String = "",
        secondaryValue: String = "",
        payload: MycoNFCPayload? = nil
    ) {
        self.id = id
        self.kind = kind
        self.primaryValue = primaryValue
        self.secondaryValue = secondaryValue
        self.payload = payload
    }

    public var subtitle: String {
        switch kind {
        case .mycoLabPass:
            if let payload {
                return "\(payload.type.localizedTitle) • \(payload.operatorName ?? "Operator")"
            }
            return primaryValue
        case .url:
            return primaryValue
        case .text:
            return primaryValue
        case .wifi:
            return "SSID: \(primaryValue)"
        case .mime:
            return "\(secondaryValue.isEmpty ? "application/json" : secondaryValue): \(primaryValue)"
        }
    }

    public func toNDEFPayloads(piHost: String, piPort: Int) -> [NFCNDEFPayload] {
        switch kind {
        case .mycoLabPass:
            guard let payload else { return [] }
            var list: [NFCNDEFPayload] = []
            let piURI = payload.toPiTapURI(host: piHost, port: piPort)
            if let r1 = NFCNDEFPayload.wellKnownTypeURIPayload(string: piURI) {
                list.append(r1)
            }
            if let r2 = NFCNDEFPayload.wellKnownTypeURIPayload(string: payload.toUniversalURI()) {
                list.append(r2)
            }
            return list
        case .url:
            let trimmed = primaryValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let r = NFCNDEFPayload.wellKnownTypeURIPayload(string: trimmed) else { return [] }
            return [r]
        case .text:
            let locale = secondaryValue.isEmpty ? Locale(identifier: "nl") : Locale(identifier: secondaryValue)
            guard let r = NFCNDEFPayload.wellKnownTypeTextPayload(string: primaryValue, locale: locale) else { return [] }
            return [r]
        case .wifi:
            guard let data = Self.buildWifiSimpleConfigData(ssid: primaryValue, password: secondaryValue) else { return [] }
            let mediaType = "application/vnd.wfa.wsc".data(using: .utf8) ?? Data()
            return [NFCNDEFPayload(format: .media, type: mediaType, identifier: Data(), payload: data)]
        case .mime:
            let mimeStr = secondaryValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "application/json" : secondaryValue
            guard let typeData = mimeStr.data(using: .utf8),
                  let bodyData = primaryValue.data(using: .utf8) else { return [] }
            return [NFCNDEFPayload(format: .media, type: typeData, identifier: Data(), payload: bodyData)]
        }
    }

    public static func buildWifiSimpleConfigData(ssid: String, password: String) -> Data? {
        let cleanSSID = ssid.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanSSID.isEmpty, let ssidBytes = cleanSSID.data(using: .utf8) else { return nil }
        let passBytes = password.data(using: .utf8) ?? Data()

        func tlv(_ type: UInt16, _ value: Data) -> Data {
            var d = Data()
            var beType = type.bigEndian
            var beLen = UInt16(value.count).bigEndian
            withUnsafeBytes(of: &beType) { d.append(contentsOf: $0) }
            withUnsafeBytes(of: &beLen) { d.append(contentsOf: $0) }
            d.append(value)
            return d
        }

        var cred = Data()
        cred.append(tlv(0x1026, Data([0x01])))
        cred.append(tlv(0x1045, ssidBytes))
        let auth: UInt16 = passBytes.isEmpty ? 0x0001 : 0x0020
        let enc: UInt16 = passBytes.isEmpty ? 0x0001 : 0x0008
        var authBE = auth.bigEndian
        var encBE = enc.bigEndian
        cred.append(tlv(0x1003, withUnsafeBytes(of: &authBE) { Data($0) }))
        cred.append(tlv(0x100F, withUnsafeBytes(of: &encBE) { Data($0) }))
        if !passBytes.isEmpty {
            cred.append(tlv(0x1027, passBytes))
        }
        cred.append(tlv(0x1020, Data(repeating: 0xFF, count: 6)))
        return tlv(0x100E, cred)
    }
}

nonisolated public struct MycoNFCInspectedRecord: Identifiable, Sendable {
    public let id: UUID
    public let index: Int
    public let tnfLabel: String
    public let typeString: String
    public let decodedKind: String
    public let summary: String
    public let rawHex: String
    public let byteCount: Int
    public let matchedPayload: MycoNFCPayload?
    public let rawFormatByte: UInt8
    public let rawTypeData: Data
    public let rawIdentifierData: Data
    public let rawPayloadData: Data

    public init(
        id: UUID = UUID(),
        index: Int,
        tnfLabel: String,
        typeString: String,
        decodedKind: String,
        summary: String,
        rawHex: String,
        byteCount: Int,
        matchedPayload: MycoNFCPayload?,
        rawFormatByte: UInt8,
        rawTypeData: Data,
        rawIdentifierData: Data,
        rawPayloadData: Data
    ) {
        self.id = id
        self.index = index
        self.tnfLabel = tnfLabel
        self.typeString = typeString
        self.decodedKind = decodedKind
        self.summary = summary
        self.rawHex = rawHex
        self.byteCount = byteCount
        self.matchedPayload = matchedPayload
        self.rawFormatByte = rawFormatByte
        self.rawTypeData = rawTypeData
        self.rawIdentifierData = rawIdentifierData
        self.rawPayloadData = rawPayloadData
    }
}

nonisolated public struct MycoNFCTagInspection: Identifiable, Sendable {
    public let id: UUID
    public let scannedAt: Date
    public let uidHex: String
    public let chipFamily: String
    public let technologies: [String]
    public let ndefStatusLabel: String
    public let isWritable: Bool
    public let isLocked: Bool
    public let usedBytes: Int
    public let capacityBytes: Int
    public let records: [MycoNFCInspectedRecord]

    public var cloneablePayloads: [NFCNDEFPayload] {
        records.compactMap { rec in
            guard let tnf = NFCTypeNameFormat(rawValue: rec.rawFormatByte) else { return nil }
            return NFCNDEFPayload(format: tnf, type: rec.rawTypeData, identifier: rec.rawIdentifierData, payload: rec.rawPayloadData)
        }
    }
}

nonisolated public struct MycoPiBadgeEntry: Identifiable, Codable, Sendable {
    public let token: String
    public let badge_id: String?
    public let type: String?
    public let operator_name: String?
    public let operator_role: String?
    public let batch_id: String?
    public let created_at: String?
    public let updated_at: String?
    public let use_count: Int?

    public var id: String { token }

    public var payloadType: MycoNFCPayloadType {
        MycoNFCPayloadType(rawValue: type ?? "badge") ?? .generalBadge
    }

    public func toPayload() -> MycoNFCPayload {
        MycoNFCPayload(
            type: payloadType,
            id: badge_id,
            badgeToken: token,
            operatorName: operator_name,
            operatorRole: operator_role,
            batchId: batch_id
        )
    }
}

nonisolated private enum MycoNFCStudioOperation: @unchecked Sendable {
    case inspectTag
    case writeRecords([NFCNDEFPayload], description: String)
    case eraseTag
    case lockTagReadOnly
}

// MARK: - CoreNFC Manager
@MainActor
public class MycoNFCManager: NSObject, ObservableObject {
    public static let shared = MycoNFCManager()
    
    nonisolated private static let cachedBadgesDefaultsKey = "mycolab_nfc_registered_badges_v1"
    private static let piLanIPDefaultsKey = "mycolab_nfc_pi_lan_ip_v1"
    
    // Status & States
    @Published public var isSupported: Bool = false
    @Published public var isHardwareEntitlementActive: Bool = false
    @Published public var isSessionActive: Bool = false
    @Published public var isWritingMode: Bool = false
    @Published public var lastStatusMessage: String = ""
    @Published public var lastWriteSucceeded: Bool? = nil
    @Published public var piSyncStatusMessage: String = ""
    @Published public var piDiscoveredLanIP: String? = nil
    @Published public var lastGeneratedTapURL: String = ""
    @Published public var lastGeneratedPayload: MycoNFCPayload? = nil
    @Published public var registeredBadges: [MycoNFCPayload] = []
    @Published public var piBadges: [MycoPiBadgeEntry] = []
    @Published public var isFetchingPiBadges: Bool = false
    @Published public var lastInspectedTag: MycoNFCTagInspection? = nil
    
    // Badge & Scanned Payload
    @Published public var lastScannedBadge: MycoLabBadge? = nil
    @Published public var lastScannedPayload: MycoNFCPayload? = nil
    @Published public var showBadgeModal: Bool = false
    @Published public var showProgrammerModal: Bool = false
    
    // Tent Onderhoudsmodus (Airlock State)
    @Published public var isTentMaintenanceMode: Bool = false
    @Published public var maintenanceStartedAt: Date? = nil
    
    // NFC Sessions (CoreNFC) - thread-safe snapshots voor delegate callbacks
    private var ndefSession: NFCNDEFReaderSession?
    private var tagSession: NFCTagReaderSession?
    nonisolated(unsafe) private var activeWriteModeFlag: Bool = false
    nonisolated(unsafe) private var activeWritePayloadSnapshot: MycoNFCPayload? = nil
    nonisolated(unsafe) private var activePiTapURISnapshot: String? = nil
    nonisolated(unsafe) private var activeStudioOperation: MycoNFCStudioOperation = .inspectTag
    
    override private init() {
        super.init()
        #if targetEnvironment(simulator)
        self.isSupported = false
        self.isHardwareEntitlementActive = false
        #else
        let avail = NFCTagReaderSession.readingAvailable || NFCNDEFReaderSession.readingAvailable
        self.isSupported = avail
        self.isHardwareEntitlementActive = avail
        #endif
        
        self.piDiscoveredLanIP = UserDefaults.standard.string(forKey: Self.piLanIPDefaultsKey)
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
    func preferredPiHostAndPort(store: MycoStore?) -> (host: String, port: Int) {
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
    
    private func candidateHosts(store: MycoStore?) -> [String] {
        var hosts = store?.candidatePiHubIPs ?? []
        if let savedLan = UserDefaults.standard.string(forKey: Self.piLanIPDefaultsKey),
           !savedLan.isEmpty,
           !hosts.contains(savedLan) {
            hosts.insert(savedLan, at: 0)
        }
        if hosts.isEmpty { hosts = ["192.168.50.115", "pi-lab.local"] }
        return hosts
    }
    
    public func openBadgeHUDManually() {
        self.showBadgeModal = true
    }
    
    // MARK: - Scan Session (Lezen voor snelle pas/actie)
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
            self.isHardwareEntitlementActive = false
            self.lastStatusMessage = "iPhone NFC-lezer niet beschikbaar (gratis Apple-team zonder NFC-entitlement) — Lab Pas & Airlock HUD geopend."
            if fallbackToHUD {
                self.showBadgeModal = true
            }
            return
        }
        
        self.isSupported = true
        self.isHardwareEntitlementActive = true
        self.isWritingMode = false
        self.activeWriteModeFlag = false
        self.activeWritePayloadSnapshot = nil
        self.activePiTapURISnapshot = nil
        self.isSessionActive = true
        self.lastStatusMessage = ""
        
        tagSession?.invalidate()
        ndefSession?.invalidate()
        ndefSession = NFCNDEFReaderSession(
            delegate: self,
            queue: nil,
            invalidateAfterFirstRead: true
        )
        ndefSession?.alertMessage = "Houd de bovenkant van je iPhone bij de MycoLab NFC Pas of Sticker..."
        ndefSession?.begin()
    }
    
    // MARK: - NFC Studio Inspect (Tag Info + UID + NDEF Records)
    public func startTagInspection() {
        #if targetEnvironment(simulator)
        let demoPayload = MycoNFCPayload(type: .generalBadge, operatorName: "Jorit (Sim)", operatorRole: "Lab Master")
        let rec = MycoNFCInspectedRecord(
            index: 0,
            tnfLabel: "Well-Known (URI)",
            typeString: "U",
            decodedKind: "URL / MycoLab Pas",
            summary: demoPayload.toPiTapURI(host: piDiscoveredLanIP ?? "192.168.50.115", port: 8088),
            rawHex: "00 68 74 74 70 ...",
            byteCount: 54,
            matchedPayload: demoPayload,
            rawFormatByte: NFCTypeNameFormat.nfcWellKnown.rawValue,
            rawTypeData: Data([0x55]),
            rawIdentifierData: Data(),
            rawPayloadData: Data()
        )
        self.lastInspectedTag = MycoNFCTagInspection(
            id: UUID(),
            scannedAt: Date(),
            uidHex: "04:A3:19:82:5C:12:80",
            chipFamily: "NTAG215 (ISO 14443-A)",
            technologies: ["ISO 14443-A", "MIFARE Ultralight", "NDEF Forum Type 2"],
            ndefStatusLabel: "Leesbaar & Beschrijfbaar",
            isWritable: true,
            isLocked: false,
            usedBytes: 58,
            capacityBytes: 504,
            records: [rec]
        )
        self.lastStatusMessage = "✅ Simulator: Tag geïnspecteerd (NTAG215 • 58/504 bytes)."
        self.playHaptic(.success)
        return
        #endif
        
        guard NFCTagReaderSession.readingAvailable else {
            self.isSupported = false
            self.isHardwareEntitlementActive = false
            self.lastWriteSucceeded = false
            self.lastStatusMessage = "⚠️ iPhone NFC-lezer is uitgeschakeld op dit gratis Apple Developer-team (NFC-entitlement vereist een betaald Apple Developer-account). Pi Hub & Android NFC werken wel direct via het tabblad Passen / Schrijven."
            return
        }
        
        self.isSupported = true
        self.isHardwareEntitlementActive = true
        self.isWritingMode = false
        self.isSessionActive = true
        self.activeStudioOperation = .inspectTag
        self.lastStatusMessage = "Houd de NFC-tag tegen de bovenkant van je iPhone om chip-info & records te lezen..."
        
        ndefSession?.invalidate()
        tagSession?.invalidate()
        tagSession = NFCTagReaderSession(pollingOption: [.iso14443, .iso15693, .iso18092], delegate: self, queue: nil)
        tagSession?.alertMessage = "Houd je NFC-pas of sticker bij je iPhone om uit te lezen..."
        tagSession?.begin()
    }
    
    // MARK: - Write Session (Enkele MycoLab Pas - wacht eerst op Pi LAN IP)
    func startWriting(payload: MycoNFCPayload, store: MycoStore? = nil) {
        saveBadgeLocally(payload)
        self.lastGeneratedPayload = payload
        self.lastWriteSucceeded = nil
        self.lastStatusMessage = "Pi Hub koppelen & LAN-adres controleren..."
        
        Task { @MainActor in
            _ = await self.registerBadgeOnPiHub(payload: payload, store: store)
            let endpoint = self.preferredPiHostAndPort(store: store)
            let piTapURL = payload.toPiTapURI(host: endpoint.host, port: endpoint.port)
            self.lastGeneratedTapURL = piTapURL
            UIPasteboard.general.string = piTapURL
            
            #if targetEnvironment(simulator)
            self.lastWriteSucceeded = true
            self.lastStatusMessage = "✅ Simulator: Pas aangemaakt + aangemeld bij Pi (\(endpoint.host)). Tap-URL gekopieerd."
            self.lastScannedPayload = payload
            self.playHaptic(.success)
            return
            #endif
            
            guard NFCTagReaderSession.readingAvailable || NFCNDEFReaderSession.readingAvailable else {
                self.isSupported = false
                self.isHardwareEntitlementActive = false
                self.lastWriteSucceeded = false
                self.lastStatusMessage = "⚠️ Pas is aangemeld bij Pi Hub (\(endpoint.host)) & link gekopieerd, maar iPhone zelf schrijven vereist een betaald Apple Developer-account. Plak de link op Android of in 'NFC Tools' voor de fysieke kaart."
                self.playHaptic(.warning)
                return
            }
            
            let record = MycoNFCWritableRecord(kind: .mycoLabPass, primaryValue: piTapURL, payload: payload)
            let ndefPayloads = record.toNDEFPayloads(piHost: endpoint.host, piPort: endpoint.port)
            self.beginTagStudioWrite(records: ndefPayloads, description: payload.type.localizedTitle, payloadSnapshot: payload, piTapURI: piTapURL)
        }
    }
    
    // MARK: - NFC Studio Multi-Record Write / Erase / Clone / Lock
    func writeStudioRecords(_ studioRecords: [MycoNFCWritableRecord], store: MycoStore? = nil) {
        let passPayloads = studioRecords.compactMap { $0.kind == .mycoLabPass ? $0.payload : nil }
        for p in passPayloads { saveBadgeLocally(p) }
        if let firstPass = passPayloads.first {
            self.lastGeneratedPayload = firstPass
        }
        self.lastWriteSucceeded = nil
        self.lastStatusMessage = "Records voorbereiden & Pi Hub synchroniseren..."
        
        Task { @MainActor in
            for p in passPayloads {
                _ = await self.registerBadgeOnPiHub(payload: p, store: store)
            }
            let endpoint = self.preferredPiHostAndPort(store: store)
            if let firstPass = passPayloads.first {
                let tapURL = firstPass.toPiTapURI(host: endpoint.host, port: endpoint.port)
                self.lastGeneratedTapURL = tapURL
                UIPasteboard.general.string = tapURL
            }
            
            let compiled = studioRecords.flatMap { $0.toNDEFPayloads(piHost: endpoint.host, piPort: endpoint.port) }
            guard !compiled.isEmpty else {
                self.lastWriteSucceeded = false
                self.lastStatusMessage = "❌ Geen geldige NDEF records om te schrijven."
                return
            }
            
            #if targetEnvironment(simulator)
            self.lastWriteSucceeded = true
            self.lastStatusMessage = "✅ Simulator: \(studioRecords.count) record(s) geschreven (\(compiled.reduce(0) { $0 + $1.payload.count }) bytes payload)."
            self.playHaptic(.success)
            return
            #endif
            
            guard NFCTagReaderSession.readingAvailable else {
                self.isSupported = false
                self.isHardwareEntitlementActive = false
                self.lastWriteSucceeded = false
                if !self.lastGeneratedTapURL.isEmpty {
                    self.lastStatusMessage = "⚠️ Pi Hub pas aangemaakt & URL gekopieerd, maar iPhone fysiek NFC-schrijven is geblokkeerd zonder betaald Apple Developer-account."
                } else {
                    self.lastStatusMessage = "⚠️ Fysiek NFC-schrijven vereist een betaald Apple Developer-account (gratis team ondersteunt geen NFC-entitlement)."
                }
                self.playHaptic(.warning)
                return
            }
            
            self.beginTagStudioWrite(
                records: compiled,
                description: "\(studioRecords.count) NDEF record(s)",
                payloadSnapshot: passPayloads.first,
                piTapURI: self.lastGeneratedTapURL.isEmpty ? nil : self.lastGeneratedTapURL
            )
        }
    }
    
    func eraseTag() {
        #if targetEnvironment(simulator)
        self.lastWriteSucceeded = true
        self.lastStatusMessage = "✅ Simulator: NFC-tag gewist (leeg NDEF record)."
        self.playHaptic(.success)
        return
        #endif
        
        guard NFCTagReaderSession.readingAvailable else {
            self.lastWriteSucceeded = false
            self.lastStatusMessage = "⚠️ Tag wissen op iPhone vereist een betaald Apple Developer-account."
            return
        }
        startTagSession(operation: .eraseTag, prompt: "Houd je NFC-tag bij de bovenkant van je iPhone om te wissen...")
    }
    
    func cloneLastInspectedTag() {
        guard let inspected = lastInspectedTag, !inspected.cloneablePayloads.isEmpty else {
            self.lastWriteSucceeded = false
            self.lastStatusMessage = "⚠️ Scan eerst een bron-tag via 'Lezen' voordat je kunt klonen."
            return
        }
        #if targetEnvironment(simulator)
        self.lastWriteSucceeded = true
        self.lastStatusMessage = "✅ Simulator: \(inspected.cloneablePayloads.count) record(s) gekloond naar doel-tag."
        self.playHaptic(.success)
        return
        #endif
        
        guard NFCTagReaderSession.readingAvailable else {
            self.lastWriteSucceeded = false
            self.lastStatusMessage = "⚠️ Klonen naar fysieke NFC-tag vereist een betaald Apple Developer-account."
            return
        }
        startTagSession(
            operation: .writeRecords(inspected.cloneablePayloads, description: "Kloon (\(inspected.records.count) records)"),
            prompt: "Houd een lege NFC-tag bij je iPhone om te klonen..."
        )
    }
    
    func lockTagReadOnly() {
        #if targetEnvironment(simulator)
        self.lastWriteSucceeded = true
        self.lastStatusMessage = "🔒 Simulator: NFC-tag permanent vergrendeld (alleen-lezen)."
        self.playHaptic(.heavy)
        return
        #endif
        
        guard NFCTagReaderSession.readingAvailable else {
            self.lastWriteSucceeded = false
            self.lastStatusMessage = "⚠️ Tag vergrendelen op iPhone vereist een betaald Apple Developer-account."
            return
        }
        startTagSession(operation: .lockTagReadOnly, prompt: "LET OP: Houd de tag bij je iPhone om PERMANENT alleen-lezen te maken...")
    }
    
    private func beginTagStudioWrite(records: [NFCNDEFPayload], description: String, payloadSnapshot: MycoNFCPayload?, piTapURI: String?) {
        self.activeWritePayloadSnapshot = payloadSnapshot
        self.activePiTapURISnapshot = piTapURI
        startTagSession(
            operation: .writeRecords(records, description: description),
            prompt: "Houd je NFC sticker of pas tegen de bovenkant van je iPhone..."
        )
    }
    
    private func startTagSession(operation: MycoNFCStudioOperation, prompt: String) {
        self.isSupported = true
        self.isHardwareEntitlementActive = true
        self.isWritingMode = true
        self.isSessionActive = true
        self.lastWriteSucceeded = nil
        self.activeStudioOperation = operation
        self.lastStatusMessage = prompt
        
        ndefSession?.invalidate()
        tagSession?.invalidate()
        tagSession = NFCTagReaderSession(pollingOption: [.iso14443, .iso15693, .iso18092], delegate: self, queue: nil)
        tagSession?.alertMessage = prompt
        tagSession?.begin()
    }
    
    /// Maakt een MycoLab pas aan op de Pi Hub en kopieert de tap-URL zonder iPhone NFC-hardware te vereisen
    @discardableResult
    func createAndRegisterPiPassOnly(payload: MycoNFCPayload, store: MycoStore?) async -> String {
        saveBadgeLocally(payload)
        self.lastGeneratedPayload = payload
        let synced = await registerBadgeOnPiHub(payload: payload, store: store)
        let endpoint = preferredPiHostAndPort(store: store)
        let tapURL = payload.toPiTapURI(host: endpoint.host, port: endpoint.port)
        self.lastGeneratedTapURL = tapURL
        UIPasteboard.general.string = tapURL
        await fetchRegisteredBadgesFromPi(store: store)
        if synced {
            self.lastStatusMessage = "✅ Pas geregistreerd op Pi (\(endpoint.host)) & link gekopieerd voor Android / NFC writer."
            self.playHaptic(.success)
        } else {
            self.lastStatusMessage = "⚠️ Pas lokaal opgeslagen & link gekopieerd, maar Pi Hub was niet bereikbaar."
            self.playHaptic(.warning)
        }
        return tapURL
    }
    
    // MARK: - Pi Hub Koppeling (Android Cleanroom Toegang & Badge Registry)
    @discardableResult
    func registerBadgeOnPiHub(payload: MycoNFCPayload, store: MycoStore?) async -> Bool {
        let port = store?.db.environmentConfig.effectivePiHubPort ?? 8088
        let hosts = candidateHosts(store: store)
        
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
            req.timeoutInterval = 2.8
            req.httpBody = body
            
            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                if let http = resp as? HTTPURLResponse, http.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   (json["success"] as? Bool) == true {
                    if let lanIP = json["lan_ip"] as? String, !lanIP.isEmpty {
                        UserDefaults.standard.set(lanIP, forKey: Self.piLanIPDefaultsKey)
                        self.piDiscoveredLanIP = lanIP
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
    
    func fetchRegisteredBadgesFromPi(store: MycoStore?) async {
        self.isFetchingPiBadges = true
        defer { self.isFetchingPiBadges = false }
        
        let port = store?.db.environmentConfig.effectivePiHubPort ?? 8088
        let hosts = candidateHosts(store: store)
        
        struct BadgesResponse: Decodable {
            let success: Bool
            let lan_ip: String?
            let badges: [MycoPiBadgeEntry]?
        }
        
        for ip in hosts {
            guard let url = URL(string: "http://\(ip):\(port)/api/app/nfc_badges") else { continue }
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.setValue("MycoLab-iOS", forHTTPHeaderField: "User-Agent")
            req.timeoutInterval = 2.8
            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                if let http = resp as? HTTPURLResponse, http.statusCode == 200,
                   let decoded = try? JSONDecoder().decode(BadgesResponse.self, from: data),
                   decoded.success {
                    if let lan = decoded.lan_ip, !lan.isEmpty {
                        UserDefaults.standard.set(lan, forKey: Self.piLanIPDefaultsKey)
                        self.piDiscoveredLanIP = lan
                    }
                    self.piBadges = decoded.badges ?? []
                    self.piSyncStatusMessage = "Pi Hub online (\(decoded.lan_ip ?? ip)) • \(self.piBadges.count) pas(sen)"
                    store?.recordHubEndpointSuccess(ip: ip)
                    return
                }
            } catch {
                continue
            }
        }
        self.piSyncStatusMessage = "Pi Hub niet bereikbaar — toont lokale cache"
    }
    
    @discardableResult
    func deleteBadgeOnPi(token: String, store: MycoStore?) async -> Bool {
        self.registeredBadges.removeAll { $0.badgeToken == token }
        if let data = try? JSONEncoder().encode(self.registeredBadges) {
            UserDefaults.standard.set(data, forKey: Self.cachedBadgesDefaultsKey)
        }
        self.piBadges.removeAll { $0.token == token }
        
        let port = store?.db.environmentConfig.effectivePiHubPort ?? 8088
        let hosts = candidateHosts(store: store)
        guard let body = try? JSONSerialization.data(withJSONObject: ["token": token]) else { return false }
        
        for ip in hosts {
            guard let url = URL(string: "http://\(ip):\(port)/api/app/nfc_delete") else { continue }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("MycoLab-iOS", forHTTPHeaderField: "User-Agent")
            req.timeoutInterval = 2.8
            req.httpBody = body
            do {
                let (_, resp) = try await URLSession.shared.data(for: req)
                if let http = resp as? HTTPURLResponse, http.statusCode == 200 {
                    playHaptic(.light)
                    return true
                }
            } catch {
                continue
            }
        }
        return false
    }
    
    @discardableResult
    func unlockAndroidKiosk(store: MycoStore?) async -> Bool {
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

// MARK: - NDEF Record Inspection Helper
extension MycoNFCManager {
    nonisolated fileprivate static func inspectRecords(in message: NFCNDEFMessage?) -> (records: [MycoNFCInspectedRecord], usedBytes: Int) {
        guard let message else { return ([], 0) }
        var result: [MycoNFCInspectedRecord] = []
        for (idx, rec) in message.records.enumerated() {
            let tnfLabel: String
            switch rec.typeNameFormat {
            case .empty: tnfLabel = "Empty"
            case .nfcWellKnown: tnfLabel = "Well-Known (TNF 1)"
            case .media: tnfLabel = "MIME Media (TNF 2)"
            case .absoluteURI: tnfLabel = "Absolute URI (TNF 3)"
            case .nfcExternal: tnfLabel = "External (TNF 4)"
            case .unknown: tnfLabel = "Unknown (TNF 5)"
            case .unchanged: tnfLabel = "Unchanged (TNF 6)"
            @unknown default: tnfLabel = "Onbekend"
            }

            let typeStr = String(data: rec.type, encoding: .utf8) ?? rec.type.map { String(format: "%02X", $0) }.joined(separator: " ")
            let hex = rec.payload.prefix(48).map { String(format: "%02X", $0) }.joined(separator: " ") + (rec.payload.count > 48 ? " …" : "")
            var decodedKind = tnfLabel
            var summary = String(data: rec.payload, encoding: .utf8) ?? "\(rec.payload.count) bytes binair"
            var matched: MycoNFCPayload? = nil

            if let uri = rec.wellKnownTypeURIPayload()?.absoluteString {
                matched = MycoNFCPayload.parse(from: uri)
                decodedKind = matched != nil ? "MycoLab URI / Pas" : "URL / URI"
                summary = uri
            } else if let text = rec.wellKnownTypeTextPayload().0 {
                matched = MycoNFCPayload.parse(from: text)
                let lang = rec.wellKnownTypeTextPayload().1?.identifier ?? ""
                decodedKind = lang.isEmpty ? "Tekst" : "Tekst (\(lang))"
                summary = text
            } else if rec.typeNameFormat == .media, typeStr.lowercased().contains("wfa.wsc") {
                decodedKind = "Wi-Fi Configuratie (WSC)"
                summary = "Wi-Fi Netwerkprofiel (\(rec.payload.count) bytes)"
            } else if rec.typeNameFormat == .media {
                decodedKind = "MIME (\(typeStr))"
            }

            result.append(MycoNFCInspectedRecord(
                index: idx,
                tnfLabel: tnfLabel,
                typeString: typeStr,
                decodedKind: decodedKind,
                summary: summary,
                rawHex: hex,
                byteCount: rec.payload.count,
                matchedPayload: matched,
                rawFormatByte: rec.typeNameFormat.rawValue,
                rawTypeData: rec.type,
                rawIdentifierData: rec.identifier,
                rawPayloadData: rec.payload
            ))
        }
        return (result, message.length)
    }
}

// MARK: - NFCTagReaderSessionDelegate (NFC Tools-Style Inspect, Multi-Write, Erase, Lock)
extension MycoNFCManager: NFCTagReaderSessionDelegate {
    nonisolated public func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {
        // Tag reader actief
    }

    nonisolated public func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: Error) {
        let nsError = error as NSError
        let isUserCancel = nsError.code == NFCReaderError.readerSessionInvalidationErrorUserCanceled.rawValue
        let errDesc = error.localizedDescription

        Task { @MainActor in
            self.isSessionActive = false
            if !isUserCancel && self.lastWriteSucceeded == nil {
                self.lastStatusMessage = "NFC sessie beëindigd: \(errDesc)"
                if self.isWritingMode {
                    self.lastWriteSucceeded = false
                }
            }
            self.isWritingMode = false
        }
    }

    nonisolated public func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
        guard tags.count == 1, let tag = tags.first else {
            session.alertMessage = "Meerdere NFC tags gedetecteerd. Houd 1 tag tegen je iPhone."
            return
        }

        let ndefTag: NFCNDEFTag
        let uidHex: String
        let chipFamily: String
        let technologies: [String]

        switch tag {
        case .miFare(let mifare):
            ndefTag = mifare
            uidHex = mifare.identifier.map { String(format: "%02X", $0) }.joined(separator: ":")
            switch mifare.mifareFamily {
            case .ultralight: chipFamily = "MIFARE Ultralight / NTAG"
            case .plus: chipFamily = "MIFARE Plus"
            case .desfire: chipFamily = "MIFARE DESFire"
            default: chipFamily = "MIFARE (Overig)"
            }
            technologies = ["ISO 14443-A", "MIFARE", "NFC-A"]
        case .iso15693(let iso15):
            ndefTag = iso15
            uidHex = iso15.identifier.map { String(format: "%02X", $0) }.joined(separator: ":")
            chipFamily = "ISO 15693 (ICODE)"
            technologies = ["ISO 15693", "NFC-V"]
        case .iso7816(let iso7816):
            ndefTag = iso7816
            uidHex = iso7816.identifier.map { String(format: "%02X", $0) }.joined(separator: ":")
            chipFamily = "ISO 7816-4 (\(iso7816.initialSelectedAID))"
            technologies = ["ISO 14443", "ISO 7816-4"]
        case .feliCa(let felica):
            ndefTag = felica
            uidHex = felica.currentIDm.map { String(format: "%02X", $0) }.joined(separator: ":")
            chipFamily = "Sony FeliCa"
            technologies = ["JIS X 6319-4", "FeliCa", "NFC-F"]
        @unknown default:
            session.invalidate(errorMessage: "Niet-ondersteund tagtype.")
            return
        }

        let operation = activeStudioOperation
        let sessionBox = NFCUncheckedSendableBox(session)
        let tagBox = NFCUncheckedSendableBox(tag)
        let ndefBox = NFCUncheckedSendableBox(ndefTag)

        session.connect(to: tagBox.value) { [weak self] error in
            guard let self else { return }
            if let error {
                sessionBox.value.invalidate(errorMessage: "Verbinden mislukt: \(error.localizedDescription)")
                return
            }

            ndefBox.value.queryNDEFStatus { status, capacity, statusErr in
                if let statusErr {
                    sessionBox.value.invalidate(errorMessage: "Statusfout: \(statusErr.localizedDescription)")
                    return
                }

                let statusLabel: String
                switch status {
                case .notSupported: statusLabel = "Geen NDEF"
                case .readOnly: statusLabel = "Alleen-lezen (Vergrendeld)"
                case .readWrite: statusLabel = "Leesbaar & Beschrijfbaar"
                @unknown default: statusLabel = "Onbekend"
                }

                switch operation {
                case .inspectTag:
                    if status == .notSupported {
                        let inspection = MycoNFCTagInspection(
                            id: UUID(), scannedAt: Date(), uidHex: uidHex, chipFamily: chipFamily,
                            technologies: technologies, ndefStatusLabel: statusLabel,
                            isWritable: false, isLocked: false, usedBytes: 0, capacityBytes: capacity, records: []
                        )
                        sessionBox.value.alertMessage = "✅ Chip geïnspecteerd (\(chipFamily))"
                        sessionBox.value.invalidate()
                        Task { @MainActor in
                            self.lastInspectedTag = inspection
                            self.lastStatusMessage = "✅ Tag gelezen: \(chipFamily) (UID: \(uidHex))"
                            self.playHaptic(.success)
                        }
                        return
                    }

                    ndefBox.value.readNDEF { msg, _ in
                        let parsed = Self.inspectRecords(in: msg)
                        let inspection = MycoNFCTagInspection(
                            id: UUID(), scannedAt: Date(), uidHex: uidHex, chipFamily: chipFamily,
                            technologies: technologies, ndefStatusLabel: statusLabel,
                            isWritable: status == .readWrite, isLocked: status == .readOnly,
                            usedBytes: parsed.usedBytes, capacityBytes: capacity, records: parsed.records
                        )
                        sessionBox.value.alertMessage = "✅ Tag gelezen: \(parsed.records.count) record(s)"
                        sessionBox.value.invalidate()
                        Task { @MainActor in
                            self.lastInspectedTag = inspection
                            if let matched = parsed.records.compactMap(\.matchedPayload).first {
                                self.lastScannedPayload = matched
                            }
                            self.lastStatusMessage = "✅ Geïnspecteerd: \(chipFamily) • \(parsed.usedBytes)/\(capacity) bytes • \(parsed.records.count) record(s)"
                            self.playHaptic(.success)
                        }
                    }

                case .writeRecords(let payloads, let description):
                    guard status == .readWrite else {
                        sessionBox.value.invalidate(errorMessage: status == .readOnly ? "Tag is alleen-lezen (vergrendeld)." : "Tag ondersteunt geen NDEF.")
                        return
                    }
                    var msg = NFCNDEFMessage(records: payloads)
                    if msg.length > capacity && payloads.count > 1,
                       let first = payloads.first {
                        let fallback = NFCNDEFMessage(records: [first])
                        if fallback.length <= capacity {
                            msg = fallback
                        }
                    }
                    guard msg.length <= capacity else {
                        sessionBox.value.invalidate(errorMessage: "Geheugen te klein (\(capacity) bytes, nodig: \(msg.length) bytes).")
                        return
                    }
                    let writtenLen = msg.length
                    ndefBox.value.writeNDEF(msg) { writeErr in
                        if let writeErr {
                            sessionBox.value.invalidate(errorMessage: "Schrijven mislukt: \(writeErr.localizedDescription)")
                            return
                        }
                        sessionBox.value.alertMessage = "✅ Geschreven naar NFC-tag!"
                        sessionBox.value.invalidate()
                        Task { @MainActor in
                            self.isWritingMode = false
                            self.lastWriteSucceeded = true
                            self.lastStatusMessage = "✅ \(description) geschreven (\(writtenLen)/\(capacity) bytes) — klaar voor iPhone & Android!"
                            self.playHaptic(.success)
                        }
                    }

                case .eraseTag:
                    guard status == .readWrite else {
                        sessionBox.value.invalidate(errorMessage: "Tag kan niet gewist worden (\(statusLabel)).")
                        return
                    }
                    let emptyRec = NFCNDEFPayload(format: .empty, type: Data(), identifier: Data(), payload: Data())
                    let emptyMsg = NFCNDEFMessage(records: [emptyRec])
                    ndefBox.value.writeNDEF(emptyMsg) { err in
                        if let err {
                            sessionBox.value.invalidate(errorMessage: "Wissen mislukt: \(err.localizedDescription)")
                            return
                        }
                        sessionBox.value.alertMessage = "✅ NFC-tag gewist!"
                        sessionBox.value.invalidate()
                        Task { @MainActor in
                            self.isWritingMode = false
                            self.lastWriteSucceeded = true
                            self.lastStatusMessage = "✅ NFC-tag succesvol gewist (leeg NDEF)."
                            self.playHaptic(.success)
                        }
                    }

                case .lockTagReadOnly:
                    guard status == .readWrite else {
                        sessionBox.value.invalidate(errorMessage: "Tag is al vergrendeld of ondersteunt geen lock.")
                        return
                    }
                    ndefBox.value.writeLock { err in
                        if let err {
                            sessionBox.value.invalidate(errorMessage: "Vergrendelen mislukt: \(err.localizedDescription)")
                            return
                        }
                        sessionBox.value.alertMessage = "🔒 Tag permanent vergrendeld!"
                        sessionBox.value.invalidate()
                        Task { @MainActor in
                            self.isWritingMode = false
                            self.lastWriteSucceeded = true
                            self.lastStatusMessage = "🔒 Tag is permanent op alleen-lezen gezet."
                            self.playHaptic(.heavy)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - NFCNDEFReaderSessionDelegate
/// CoreNFC dispatches all session and tag completion handlers on the session's serial queue.
nonisolated private struct NFCUncheckedSendableBox<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) {
        self.value = value
    }
}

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
            let sessionBox = NFCUncheckedSendableBox(session)
            let tagBox = NFCUncheckedSendableBox(first)
            session.connect(to: first) { error in
                if let error = error {
                    sessionBox.value.invalidate(errorMessage: "Verbinden mislukt: \(error.localizedDescription)")
                    return
                }
                tagBox.value.queryNDEFStatus { status, _, statusErr in
                    if let statusErr = statusErr {
                        sessionBox.value.invalidate(errorMessage: "Statusfout: \(statusErr.localizedDescription)")
                        return
                    }
                    if status == .notSupported {
                        sessionBox.value.invalidate(errorMessage: "Deze tag ondersteunt geen NDEF.")
                        return
                    }
                    tagBox.value.readNDEF { msg, readErr in
                        if let msg = msg {
                            self.handleReadNDEFMessages([msg], session: sessionBox.value)
                        } else if let readErr = readErr {
                            sessionBox.value.invalidate(errorMessage: "Lege of onleesbare tag (\(readErr.localizedDescription)). Programmeer hem eerst via NFC Studio.")
                        } else {
                            sessionBox.value.invalidate(errorMessage: "Lege NFC tag — programmeer hem eerst via NFC Studio.")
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
        let sessionBox = NFCUncheckedSendableBox(session)
        let tagBox = NFCUncheckedSendableBox(tag)
        
        session.connect(to: tag) { [weak self] (error: Error?) in
            guard let self = self else { return }
            if let error = error {
                sessionBox.value.invalidate(errorMessage: "Verbindingsfout: \(error.localizedDescription)")
                return
            }
            
            tagBox.value.queryNDEFStatus { (status: NFCNDEFStatus, capacity: Int, error: Error?) in
                if let error = error {
                    sessionBox.value.invalidate(errorMessage: "Statusfout: \(error.localizedDescription)")
                    return
                }
                
                switch status {
                case .notSupported:
                    sessionBox.value.invalidate(errorMessage: "Deze tag ondersteunt geen NDEF.")
                case .readOnly:
                    sessionBox.value.invalidate(errorMessage: "Deze tag is beveiligd tegen schrijven (alleen-lezen).")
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
                        sessionBox.value.invalidate(errorMessage: "Fout bij opmaken NDEF record.")
                        return
                    }
                    
                    var ndefMessage = NFCNDEFMessage(records: records)
                    if ndefMessage.length > capacity && records.count > 1 {
                        ndefMessage = NFCNDEFMessage(records: [records[0]])
                    }
                    
                    if ndefMessage.length > capacity {
                        sessionBox.value.invalidate(errorMessage: "Tag geheugen te klein (\(capacity) bytes, nodig: \(ndefMessage.length) bytes).")
                        return
                    }
                    
                    tagBox.value.writeNDEF(ndefMessage) { (writeError: Error?) in
                        if let writeError = writeError {
                            sessionBox.value.invalidate(errorMessage: "Schrijven mislukt: \(writeError.localizedDescription)")
                        } else {
                            sessionBox.value.alertMessage = "✅ Geprogrammeerd voor iPhone & Android!"
                            sessionBox.value.invalidate()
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
                    sessionBox.value.invalidate(errorMessage: "Onbekende tag status.")
                }
            }
        }
    }
}
