//
//  MycoLabNFCBadgeViews.swift
//  MycoLab
//
//  Created for MycoLab Smart Mycological Ecosystem.
//  Holographic Operator Keycard HUD & Universal NFC Tag Programmer Studio.
//

import SwiftUI

// MARK: - Holographic Operator Lab Badge HUD Sheet
public struct MycoLabBadgeHUDSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var nfcManager = MycoNFCManager.shared
    @EnvironmentObject var store: MycoStore
    
    @State private var isPulsing: Bool = false
    @State private var showNoteAlert: Bool = false
    @State private var noteText: String = ""
    @State private var actionFeedback: String? = nil
    
    public init() {}
    
    public var body: some View {
        NavigationView {
            ZStack {
                // Background futuristic dark gradient
                LinearGradient(
                    colors: [
                        Color(red: 0.05, green: 0.08, blue: 0.12),
                        Color(red: 0.02, green: 0.04, blue: 0.06)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()
                
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 22) {
                        
                        // MARK: - Holographic Keycard Card
                        holographicKeycardView
                            .padding(.top, 10)
                        
                        if !nfcManager.lastStatusMessage.isEmpty {
                            HStack(spacing: 8) {
                                Image(systemName: "info.circle.fill")
                                    .foregroundColor(.cyan)
                                Text(nfcManager.lastStatusMessage)
                                    .font(.caption)
                                    .foregroundColor(.white.opacity(0.9))
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color.cyan.opacity(0.12)))
                        }
                        
                        // MARK: - Tent Onderhoudsmodus (Airlock Switch)
                        tentAirlockMaintenanceCard
                        
                        // MARK: - Android Kiosk & Fysieke Scan Snelkoppeling
                        HStack(spacing: 10) {
                            Button {
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                                    nfcManager.startScanning(fallbackToHUD: true)
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "wave.3.forward")
                                        .foregroundColor(.cyan)
                                    Text(store.t(nl: "Scan NFC Pas", en: "Scan NFC Tag"))
                                        .font(.caption.bold())
                                        .foregroundColor(.white)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(
                                    RoundedRectangle(cornerRadius: 12)
                                        .fill(Color.cyan.opacity(0.14))
                                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.cyan.opacity(0.35), lineWidth: 1))
                                )
                            }
                            .buttonStyle(.plain)
                            
                            Button {
                                Task {
                                    let ok = await nfcManager.unlockAndroidKiosk(store: store)
                                    withAnimation {
                                        actionFeedback = ok
                                            ? store.t(nl: "Android Cleanroom scherm ontgrendeld!", en: "Android Cleanroom screen unlocked!")
                                            : store.t(nl: "Pi Hub niet bereikbaar op netwerk", en: "Pi Hub unreachable on network")
                                    }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "lock.open.display")
                                        .foregroundColor(.green)
                                    Text(store.t(nl: "Ontgrendel Android", en: "Unlock Android"))
                                        .font(.caption.bold())
                                        .foregroundColor(.white)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(
                                    RoundedRectangle(cornerRadius: 12)
                                        .fill(Color.green.opacity(0.14))
                                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.green.opacity(0.35), lineWidth: 1))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                        
                        // MARK: - Handmatige Directe Acties Grid
                        manualActionsGrid
                        
                        // MARK: - Status & Feedback
                        if let feedback = actionFeedback {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.green)
                                Text(feedback)
                                    .font(.caption.bold())
                                    .foregroundColor(.white)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Color.green.opacity(0.15)))
                            .transition(.opacity.combined(with: .scale))
                        }
                        
                        // MARK: - Programmeren Knop
                        Button {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                                nfcManager.showProgrammerModal = true
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "wave.3.forward.circle.fill")
                                    .foregroundColor(.cyan)
                                Text(store.t(nl: "Programmeer een nieuwe NFC tag of sticker", en: "Program a new NFC tag or sticker"))
                                    .font(.subheadline.bold())
                                    .foregroundColor(.white.opacity(0.9))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                RoundedRectangle(cornerRadius: 14)
                                    .fill(Color.white.opacity(0.06))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14)
                                            .stroke(Color.cyan.opacity(0.3), lineWidth: 1)
                                    )
                            )
                        }
                        .padding(.top, 6)
                        
                        Spacer(minLength: 40)
                    }
                    .padding(.horizontal, 18)
                }
            }
            .navigationTitle(store.t(nl: "NFC Lab Pas Herkend", en: "NFC Lab Badge Recognized"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(store.t(nl: "Sluit", en: "Done")) {
                        dismiss()
                    }
                    .foregroundColor(.cyan)
                    .font(.body.bold())
                }
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        }
        .alert(store.t(nl: "Snelle Kweeknotitie Loggen", en: "Log Quick Grow Note"), isPresented: $showNoteAlert) {
            TextField(store.t(nl: "Notitie bijv: Tent geïnspecteerd, pins zichtbaar", en: "Note e.g: Inspected tent, pins visible"), text: $noteText)
            Button(store.t(nl: "Opslaan", en: "Save")) {
                let op = nfcManager.lastScannedBadge?.operatorName ?? "Operator"
                store.db.environmentConfig.lastAutopilotLogMessage = "📝 [\(op)]: \(noteText)"
                store.db.environmentConfig.lastAutopilotLogTime = Date()
                store.save()
                actionFeedback = store.t(nl: "Notitie opgeslagen in logboek!", en: "Note saved to logbook!")
                noteText = ""
            }
            Button(store.t(nl: "Annuleer", en: "Cancel"), role: .cancel) {}
        }
    }
    
    // MARK: - Holographic Keycard Graphic
    private var holographicKeycardView: some View {
        let badge = nfcManager.lastScannedBadge ?? MycoLabBadge()
        
        return ZStack {
            // Shiny Metallic Cyber Background
            RoundedRectangle(cornerRadius: 22)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.12, green: 0.16, blue: 0.24),
                            Color(red: 0.08, green: 0.10, blue: 0.16)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 22)
                        .stroke(
                            LinearGradient(
                                colors: [
                                    Color.cyan.opacity(0.8),
                                    Color.green.opacity(0.6),
                                    Color.blue.opacity(0.4)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.5
                        )
                )
                .shadow(color: Color.cyan.opacity(0.25), radius: 16, x: 0, y: 8)
            
            // Background Watermark / Circuit lines
            HStack {
                Spacer()
                Image(systemName: "wave.3.right.circle.fill")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 140, height: 140)
                    .foregroundColor(Color.cyan.opacity(0.04))
                    .offset(x: 20, y: 10)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22))
            
            // Card Content
            VStack(alignment: .leading, spacing: 14) {
                // Top Row: Brand & Chip
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("MYCOLAB")
                                .font(.system(size: 15, weight: .black, design: .monospaced))
                                .foregroundColor(.cyan)
                            Text("•")
                                .foregroundColor(.white.opacity(0.4))
                            Text("SMART ACCESS")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundColor(.white.opacity(0.6))
                        }
                        Text("AUTONOMOUS MYCOLOGY LAB PASS")
                            .font(.system(size: 8, weight: .medium, design: .monospaced))
                            .foregroundColor(.white.opacity(0.4))
                    }
                    
                    Spacer()
                    
                    // Golden Chip Graphic
                    ZStack {
                        RoundedRectangle(cornerRadius: 5)
                            .fill(LinearGradient(colors: [Color.yellow.opacity(0.9), Color.orange], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 34, height: 26)
                            .overlay(
                                RoundedRectangle(cornerRadius: 5)
                                    .stroke(Color.white.opacity(0.4), lineWidth: 0.5)
                            )
                        
                        Image(systemName: "wave.3.forward")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.black.opacity(0.7))
                    }
                }
                
                Spacer(minLength: 12)
                
                // Middle: Operator Identity
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(Color.cyan.opacity(0.2))
                            .frame(width: 52, height: 52)
                            .overlay(
                                Circle()
                                    .stroke(Color.cyan, lineWidth: isPulsing ? 2.5 : 1.0)
                                    .scaleEffect(isPulsing ? 1.05 : 0.98)
                            )
                        
                        Image(systemName: "person.badge.shield.checkmark.fill")
                            .font(.system(size: 24))
                            .foregroundColor(.cyan)
                    }
                    
                    VStack(alignment: .leading, spacing: 4) {
                        Text(badge.operatorName)
                            .font(.system(size: 20, weight: .heavy, design: .rounded))
                            .foregroundColor(.white)
                        
                        Text(badge.operatorRole)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.cyan.opacity(0.9))
                    }
                }
                
                Spacer(minLength: 12)
                
                // Bottom Row: Badge ID & Scan Verification
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("BADGE ID")
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .foregroundColor(.white.opacity(0.4))
                        Text(badge.badgeCode)
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundColor(.white.opacity(0.85))
                    }
                    
                    Spacer()
                    
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 7, height: 7)
                            .shadow(color: .green, radius: 4)
                        Text(store.t(nl: "Geverifieerd", en: "Verified"))
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.green)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.green.opacity(0.12)))
                }
            }
            .padding(20)
        }
        .frame(height: 205)
    }
    
    // MARK: - Airlock / Tent Onderhoudsmodus Switch
    private var tentAirlockMaintenanceCard: some View {
        let isMaintenance = nfcManager.isTentMaintenanceMode
        
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(isMaintenance ? Color.orange.opacity(0.2) : Color.green.opacity(0.15))
                        .frame(width: 44, height: 44)
                    
                    Image(systemName: isMaintenance ? "tent.fill" : "door.left.hand.open")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(isMaintenance ? .orange : .green)
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(store.t(nl: "Tent Onderhoudsmodus (Airlock)", en: "Tent Maintenance Mode (Airlock)"))
                            .font(.headline)
                            .foregroundColor(.white)
                        
                        if isMaintenance {
                            Text("ACTIEF")
                                .font(.system(size: 9, weight: .black))
                                .foregroundColor(.black)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.orange))
                        }
                    }
                    
                    Text(
                        isMaintenance
                            ? store.t(nl: "Mist & afzuiging gepauzeerd • Inspectielicht aan", en: "Mist & fan paused • Inspection light ON")
                            : store.t(nl: "Kweektent verzegeld • Autopilot actief", en: "Tent sealed • Autopilot active")
                    )
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.65))
                }
                
                Spacer()
                
                // Direct Toggle Switch
                Toggle("", isOn: Binding(
                    get: { isMaintenance },
                    set: { _ in
                        withAnimation(.spring()) {
                            nfcManager.toggleMaintenanceMode(store: store)
                            actionFeedback = isMaintenance
                                ? store.t(nl: "Onderhoud beëindigd • Autopilot hervat", en: "Maintenance ended • Autopilot resumed")
                                : store.t(nl: "Onderhoud gestart • Mist/ventilator gepauzeerd", en: "Maintenance started • Mist/fan paused")
                        }
                    }
                ))
                .labelsHidden()
                .tint(Color.orange)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18)
                .fill(isMaintenance ? Color.orange.opacity(0.1) : Color.white.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 18)
                        .stroke(isMaintenance ? Color.orange.opacity(0.5) : Color.white.opacity(0.1), lineWidth: 1)
                )
        )
    }
    
    // MARK: - Handmatige Directe Acties Grid
    private var manualActionsGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(store.t(nl: "SNELLE COMMANDO'S", en: "QUICK COMMANDS"))
                .font(.caption.bold())
                .foregroundColor(.white.opacity(0.5))
                .padding(.horizontal, 4)
            
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                // 1. FAE Ventilatie Boost
                quickActionButton(
                    icon: "wind",
                    color: .cyan,
                    title: store.t(nl: "FAE Boost (3m)", en: "FAE Boost (3m)"),
                    subtitle: store.t(nl: "Verse lucht forceren", en: "Force fresh air")
                ) {
                    nfcManager.triggerFaeBoost(store: store, minutes: 3)
                    withAnimation {
                        actionFeedback = store.t(nl: "Ventilator 3m ingeschakeld!", en: "Fan switched ON for 3m!")
                    }
                }
                
                // 2. Mist / Nevel Burst
                quickActionButton(
                    icon: "humidity.fill",
                    color: .blue,
                    title: store.t(nl: "Mist Burst (90s)", en: "Mist Burst (90s)"),
                    subtitle: store.t(nl: "RV snel op peil brengen", en: "Quick moisture pulse")
                ) {
                    nfcManager.triggerMistBurst(store: store, seconds: 90)
                    withAnimation {
                        actionFeedback = store.t(nl: "Luchtbevochtiger 90s gestart!", en: "Humidifier started for 90s!")
                    }
                }
                
                // 3. Kweeklamp / Werklicht
                quickActionButton(
                    icon: "lightbulb.fill",
                    color: .yellow,
                    title: store.t(nl: "Werkverlichting", en: "Work Lighting"),
                    subtitle: store.t(nl: "Lamp aan/uit schakelen", en: "Toggle grow/work light")
                ) {
                    nfcManager.triggerLightToggle(store: store)
                    withAnimation {
                        actionFeedback = store.t(nl: "Lamp geschakeld!", en: "Light toggled!")
                    }
                }
                
                // 4. Snelle Kweeknotitie
                quickActionButton(
                    icon: "square.and.pencil",
                    color: .green,
                    title: store.t(nl: "Inspectie Log", en: "Inspection Log"),
                    subtitle: store.t(nl: "Notitie toevoegen", en: "Add observation note")
                ) {
                    showNoteAlert = true
                }
            }
        }
    }
    
    private func quickActionButton(
        icon: String,
        color: Color,
        title: String,
        subtitle: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    ZStack {
                        Circle()
                            .fill(color.opacity(0.18))
                            .frame(width: 36, height: 36)
                        
                        Image(systemName: icon)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(color)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white.opacity(0.3))
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.bold())
                        .foregroundColor(.white)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.5))
                }
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.white.opacity(0.05))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(color.opacity(0.25), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - NFC Studio Sheet ("NFC Tools"-stijl Lezen / Schrijven / Tools / Passen)
private enum MycoNFCStudioTab: String, CaseIterable, Identifiable {
    case read = "Lezen"
    case write = "Schrijven"
    case tools = "Tools"
    case passes = "Passen"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .read: return "wave.3.left"
        case .write: return "square.and.pencil"
        case .tools: return "wrench.and.screwdriver.fill"
        case .passes: return "person.crop.rectangle.stack.fill"
        }
    }
}

public struct MycoNFCProgrammerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var nfcManager = MycoNFCManager.shared
    @EnvironmentObject var store: MycoStore

    @State private var activeTab: MycoNFCStudioTab = .write
    @State private var selectedType: MycoNFCPayloadType = .generalBadge
    @State private var operatorName: String = ""
    @State private var operatorRole: String = ""
    @State private var batchName: String = "Golden Teacher (Batch #01)"

    // Multi-record builder state
    @State private var selectedKind: MycoNFCRecordKind = .mycoLabPass
    @State private var primaryInput: String = ""
    @State private var secondaryInput: String = ""
    @State private var draftRecords: [MycoNFCWritableRecord] = []
    @State private var showLockConfirm: Bool = false

    public init() {}

    public var body: some View {
        NavigationView {
            ZStack {
                Color(red: 0.05, green: 0.07, blue: 0.11).ignoresSafeArea()

                VStack(spacing: 0) {
                    // Segmented Studio Tabs
                    studioTabBar
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 10)

                    ScrollView {
                        VStack(spacing: 16) {
                            statusBannerSection

                            switch activeTab {
                            case .read:
                                readTabContent
                            case .write:
                                writeTabContent
                            case .tools:
                                toolsTabContent
                            case .passes:
                                passesTabContent
                            }

                            Spacer(minLength: 32)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                    }
                }
            }
            .navigationTitle("NFC Studio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(store.t(nl: "Sluit", en: "Done")) {
                        dismiss()
                    }
                    .foregroundColor(.cyan)
                    .font(.body.bold())
                }
            }
        }
        .onAppear {
            self.operatorName = UserDefaults.standard.string(forKey: "mycolab_nfc_operator_name") ?? "Jorit"
            self.operatorRole = UserDefaults.standard.string(forKey: "mycolab_nfc_operator_role") ?? "Hoofd Mycoloog / Lab Master"
            Task { await nfcManager.fetchRegisteredBadgesFromPi(store: store) }
        }
        .alert("Tag permanent vergrendelen?", isPresented: $showLockConfirm) {
            Button("Annuleer", role: .cancel) {}
            Button("Vergrendel Alleen-Lezen", role: .destructive) {
                nfcManager.lockTagReadOnly()
            }
        } message: {
            Text("Deze actie is ONOMKEERBAAR. De NFC-tag kan hierna nooit meer worden herschreven of gewist.")
        }
    }

    private var studioTabBar: some View {
        HStack(spacing: 6) {
            ForEach(MycoNFCStudioTab.allCases) { tab in
                Button {
                    activeTab = tab
                    if tab == .passes {
                        Task { await nfcManager.fetchRegisteredBadgesFromPi(store: store) }
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 13, weight: .semibold))
                        Text(tab.rawValue)
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundColor(activeTab == tab ? .black : .white.opacity(0.75))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(activeTab == tab ? Color.cyan : Color.white.opacity(0.06))
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var statusBannerSection: some View {
        if !nfcManager.isHardwareEntitlementActive {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "info.circle.fill")
                    .foregroundColor(.orange)
                    .font(.subheadline)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Gratis Apple Developer-team: fysieke iPhone NFC geblokkeerd")
                        .font(.caption.bold())
                        .foregroundColor(.orange)
                    Text("Pi Hub pas-registratie, Android tap-URL's, Passen-beheer en klembord-export werken volledig. Fysiek NFC-lezen/schrijven via iPhone vereist een betaald Apple Developer-account.")
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.78))
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.orange.opacity(0.12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.orange.opacity(0.35), lineWidth: 1))
            )
        }

        if !nfcManager.lastStatusMessage.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: nfcManager.lastWriteSucceeded == true ? "checkmark.circle.fill" : (nfcManager.lastWriteSucceeded == false ? "exclamationmark.triangle.fill" : "wave.3.forward.circle"))
                    .foregroundColor(nfcManager.lastWriteSucceeded == true ? .green : (nfcManager.lastWriteSucceeded == false ? .orange : .cyan))
                Text(nfcManager.lastStatusMessage)
                    .font(.caption.bold())
                    .foregroundColor(.white)
                Spacer()
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill((nfcManager.lastWriteSucceeded == true ? Color.green : Color.cyan).opacity(0.12))
            )
        }
    }

    // MARK: Tab 1 - Lezen (Tag & Record Inspector)
    private var readTabContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                nfcManager.startTagInspection()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "wave.3.left.circle.fill")
                        .font(.title3)
                    Text("Scan & Inspecteer NFC Tag")
                        .font(.headline.bold())
                }
                .foregroundColor(.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(LinearGradient(colors: [.cyan, .green], startPoint: .leading, endPoint: .trailing))
                )
            }
            .buttonStyle(.plain)

            if let tag = nfcManager.lastInspectedTag {
                VStack(alignment: .leading, spacing: 8) {
                    Text("TAG HARDWARE & GEHEUGEN")
                        .font(.caption2.bold())
                        .foregroundColor(.white.opacity(0.55))

                    infoRow("UID (Serienummer)", value: tag.uidHex, mono: true)
                    infoRow("Chipfamilie", value: tag.chipFamily)
                    infoRow("Technologieën", value: tag.technologies.joined(separator: ", "))
                    infoRow("Status", value: tag.ndefStatusLabel)
                    infoRow("Geheugen", value: "\(tag.usedBytes) / \(tag.capacityBytes) bytes")

                    if tag.capacityBytes > 0 {
                        ProgressView(value: Double(min(tag.usedBytes, tag.capacityBytes)), total: Double(tag.capacityBytes))
                            .tint(.cyan)
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.05)))

                VStack(alignment: .leading, spacing: 10) {
                    Text("NDEF RECORDS (\(tag.records.count))")
                        .font(.caption2.bold())
                        .foregroundColor(.white.opacity(0.55))

                    if tag.records.isEmpty {
                        Text("Geen NDEF records aanwezig op deze tag.")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.6))
                    } else {
                        ForEach(tag.records) { rec in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("#\(rec.index + 1) • \(rec.decodedKind)")
                                        .font(.caption.bold())
                                        .foregroundColor(.cyan)
                                    Spacer()
                                    Text("\(rec.byteCount) B")
                                        .font(.caption2.monospaced())
                                        .foregroundColor(.white.opacity(0.5))
                                }
                                Text(rec.summary)
                                    .font(.caption)
                                    .foregroundColor(.white)
                                    .textSelection(.enabled)
                                Text("\(rec.tnfLabel) | Type: \(rec.typeString) | Hex: \(rec.rawHex)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.55))

                                HStack(spacing: 8) {
                                    Button("Kopieer") {
                                        UIPasteboard.general.string = rec.summary
                                        nfcManager.lastStatusMessage = "✅ Record gekopieerd naar klembord."
                                    }
                                    .font(.caption2.bold())
                                    .foregroundColor(.cyan)

                                    if let matched = rec.matchedPayload {
                                        Button("Activeer Pas") {
                                            nfcManager.simulateScan(payload: matched)
                                        }
                                        .font(.caption2.bold())
                                        .foregroundColor(.green)
                                    }
                                }
                            }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.05)))
                        }
                    }
                }
            } else {
                Text("Houd een NTAG213, NTAG215, NTAG216 of MIFARE tag tegen je iPhone om UID, chip-type, geheugen en alle records te bekijken.")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.65))
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.04)))
            }
        }
    }

    // MARK: Tab 2 - Schrijven (Multi-Record Builder + MycoLab Pas)
    private var writeTabContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            let piEndpoint = nfcManager.preferredPiHostAndPort(store: store)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "server.rack")
                        .foregroundColor(.green)
                    Text("Pi Hub Android Target: http://\(piEndpoint.host):\(piEndpoint.port)/nfc/tap")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(.cyan)
                }
                if !nfcManager.piSyncStatusMessage.isEmpty {
                    Text(nfcManager.piSyncStatusMessage)
                        .font(.caption2)
                        .foregroundColor(.green)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.05)))

            // Kies record soort
            Text("RECORD TOEVOEGEN OF DIRECT SCHRIJVEN")
                .font(.caption2.bold())
                .foregroundColor(.white.opacity(0.55))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(MycoNFCRecordKind.allCases) { kind in
                        Button {
                            selectedKind = kind
                            primaryInput = ""
                            secondaryInput = ""
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: kind.icon)
                                Text(kind.rawValue)
                            }
                            .font(.caption.bold())
                            .foregroundColor(selectedKind == kind ? .black : .white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(selectedKind == kind ? Color.cyan : Color.white.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Velden voor geselecteerd recordtype
            VStack(alignment: .leading, spacing: 10) {
                if selectedKind == .mycoLabPass {
                    ForEach(MycoNFCPayloadType.allCases, id: \.self) { type in
                        Button {
                            selectedType = type
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: type.icon)
                                    .foregroundColor(selectedType == type ? .cyan : .white.opacity(0.7))
                                Text(type.localizedTitle)
                                    .font(.caption.bold())
                                    .foregroundColor(.white)
                                Spacer()
                                if selectedType == type {
                                    Image(systemName: "checkmark.circle.fill").foregroundColor(.cyan)
                                }
                            }
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(selectedType == type ? Color.cyan.opacity(0.12) : Color.white.opacity(0.04))
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(selectedType == type ? Color.cyan : Color.white.opacity(0.08), lineWidth: 1))
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    if selectedType == .generalBadge {
                        studioField("Naam Operator (bijv. Jorit)", text: $operatorName)
                        studioField("Rol (bijv. Hoofd Mycoloog)", text: $operatorRole)
                    } else if selectedType == .batchTag {
                        studioField("Batch / Soortnaam", text: $batchName)
                    }
                } else if selectedKind == .url {
                    studioField("https://... of http://192.168...", text: $primaryInput)
                } else if selectedKind == .text {
                    studioField("Tekst voor op NFC tag", text: $primaryInput)
                    studioField("Taalcode (optioneel, standaard: nl)", text: $secondaryInput)
                } else if selectedKind == .wifi {
                    studioField("Wi-Fi Netwerknaam (SSID)", text: $primaryInput)
                    studioField("Wachtwoord (leeg laten indien open)", text: $secondaryInput)
                } else if selectedKind == .mime {
                    studioField("MIME type (bijv. application/json)", text: $secondaryInput)
                    studioField("Inhoud / JSON payload", text: $primaryInput)
                }

                Button {
                    let rec = buildCurrentRecord()
                    draftRecords.append(rec)
                    if selectedKind != .mycoLabPass {
                        primaryInput = ""
                        secondaryInput = ""
                    }
                } label: {
                    Label("Voeg Record Toe aan Wachtrij (\(draftRecords.count))", systemImage: "plus.circle.fill")
                        .font(.caption.bold())
                        .foregroundColor(.cyan)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.cyan.opacity(0.12)))
                }
                .buttonStyle(.plain)
            }

            if !draftRecords.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("WACHTRIJ (\(draftRecords.count) RECORD(S))")
                            .font(.caption2.bold())
                            .foregroundColor(.white.opacity(0.55))
                        Spacer()
                        Button("Wis Lijst") { draftRecords.removeAll() }
                            .font(.caption2.bold())
                            .foregroundColor(.orange)
                    }

                    ForEach(draftRecords) { rec in
                        HStack(spacing: 10) {
                            Image(systemName: rec.kind.icon).foregroundColor(.cyan)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rec.kind.rawValue).font(.caption.bold()).foregroundColor(.white)
                                Text(rec.subtitle).font(.caption2).foregroundColor(.white.opacity(0.65)).lineLimit(1)
                            }
                            Spacer()
                            Button {
                                draftRecords.removeAll { $0.id == rec.id }
                            } label: {
                                Image(systemName: "trash").foregroundColor(.red.opacity(0.85))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.05)))
                    }
                }
            }

            // Schrijf actieknoppen
            VStack(spacing: 10) {
                Button {
                    let recordsToWrite = draftRecords.isEmpty ? [buildCurrentRecord()] : draftRecords
                    saveDefaultProfileIfNeeded()
                    nfcManager.writeStudioRecords(recordsToWrite, store: store)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "wave.3.forward")
                        Text(draftRecords.isEmpty ? "Schrijf naar NFC Tag / Pas" : "Schrijf \(draftRecords.count) Record(s) naar Tag")
                            .font(.headline.bold())
                    }
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: 14).fill(LinearGradient(colors: [.cyan, .green], startPoint: .leading, endPoint: .trailing)))
                }
                .buttonStyle(.plain)

                if selectedKind == .mycoLabPass {
                    Button {
                        let payload = makeCurrentPayload()
                        saveDefaultProfileIfNeeded()
                        Task {
                            _ = await nfcManager.createAndRegisterPiPassOnly(payload: payload, store: store)
                        }
                    } label: {
                        Label("Registreer op Pi Hub & Kopieer Android Link", systemImage: "link.badge.plus")
                            .font(.caption.bold())
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                }
            }

            if !nfcManager.lastGeneratedTapURL.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("UNIVERSELE PAS-URL (ANDROID WALLPANEL / CHROME + IPHONE)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white.opacity(0.6))
                    Text(nfcManager.lastGeneratedTapURL)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.cyan)
                        .textSelection(.enabled)
                    Button {
                        UIPasteboard.general.string = nfcManager.lastGeneratedTapURL
                        nfcManager.lastStatusMessage = "✅ Tap-URL gekopieerd naar klembord!"
                    } label: {
                        Label("Kopieer Tap-URL", systemImage: "doc.on.doc.fill")
                            .font(.caption.bold())
                            .foregroundColor(.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.cyan))
                    }
                    .buttonStyle(.plain)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.cyan.opacity(0.1)).overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.cyan.opacity(0.35), lineWidth: 1)))
            }
        }
    }

    // MARK: Tab 3 - Tools (Wis, Kloon, Lock, Pi Kiosk Test)
    private var toolsTabContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            toolCard(
                title: "Wis NFC Tag",
                subtitle: "Overschrijft de tag met een leeg NDEF-record zodat hij opnieuw gebruikt kan worden.",
                icon: "eraser.fill",
                color: .orange
            ) {
                nfcManager.eraseTag()
            }

            toolCard(
                title: "Kloon Laatste Gelezen Tag",
                subtitle: nfcManager.lastInspectedTag.map { "Kopieer \($0.records.count) record(s) van UID \($0.uidHex)" } ?? "Scan eerst een bron-tag in het tabblad 'Lezen'.",
                icon: "doc.on.doc.fill",
                color: .cyan
            ) {
                nfcManager.cloneLastInspectedTag()
            }

            toolCard(
                title: "Vergrendel Alleen-Lezen",
                subtitle: "Maakt de NFC tag permanent alleen-lezen (kan niet ongedaan worden gemaakt).",
                icon: "lock.fill",
                color: .red
            ) {
                showLockConfirm = true
            }

            toolCard(
                title: "Ontgrendel Android Kiosk (Pi Test)",
                subtitle: "Stuurt direct een geldige operator-sessie naar Pi Hub (/api/app/nfc_unlock_kiosk).",
                icon: "lock.open.display",
                color: .green
            ) {
                Task {
                    let ok = await nfcManager.unlockAndroidKiosk(store: store)
                    nfcManager.lastWriteSucceeded = ok
                    nfcManager.lastStatusMessage = ok ? "✅ Android Kiosk op Pi Hub ontgrendeld!" : "❌ Pi Hub niet bereikbaar voor kiosk-ontgrendeling."
                }
            }
        }
    }

    // MARK: Tab 4 - Passen (Pi Hub Badge Registry + Cache)
    private var passesTabContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("GEREGISTREERDE MYCOLAB PASSEN")
                        .font(.caption2.bold())
                        .foregroundColor(.white.opacity(0.55))
                    Text(nfcManager.piSyncStatusMessage.isEmpty ? "Synchroniseer met Pi Hub voor live status" : nfcManager.piSyncStatusMessage)
                        .font(.caption2)
                        .foregroundColor(.cyan)
                }
                Spacer()
                Button {
                    Task { await nfcManager.fetchRegisteredBadgesFromPi(store: store) }
                } label: {
                    if nfcManager.isFetchingPiBadges {
                        ProgressView().tint(.cyan)
                    } else {
                        Label("Vernieuw", systemImage: "arrow.clockwise")
                            .font(.caption.bold())
                            .foregroundColor(.cyan)
                    }
                }
                .buttonStyle(.plain)
            }

            let endpoint = nfcManager.preferredPiHostAndPort(store: store)

            if !nfcManager.piBadges.isEmpty {
                ForEach(nfcManager.piBadges) { entry in
                    let payload = entry.toPayload()
                    let tapURL = payload.toPiTapURI(host: endpoint.host, port: endpoint.port)
                    passRow(
                        title: "\(payload.type.localizedTitle)",
                        subtitle: "\(entry.operator_name ?? "Operator") • \(entry.operator_role ?? "") • Scans: \(entry.use_count ?? 0)",
                        token: entry.token,
                        tapURL: tapURL,
                        payload: payload
                    )
                }
            } else if !nfcManager.registeredBadges.isEmpty {
                ForEach(nfcManager.registeredBadges, id: \.badgeToken) { payload in
                    let tapURL = payload.toPiTapURI(host: endpoint.host, port: endpoint.port)
                    passRow(
                        title: payload.type.localizedTitle,
                        subtitle: "\(payload.operatorName ?? "Operator") • Lokaal gecached",
                        token: payload.badgeToken,
                        tapURL: tapURL,
                        payload: payload
                    )
                }
            } else {
                Text("Nog geen passen geregistreerd. Maak er een aan in het tabblad 'Schrijven'.")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.04)))
            }
        }
    }

    // MARK: - Helpers
    private func makeCurrentPayload() -> MycoNFCPayload {
        MycoNFCPayload(
            type: selectedType,
            operatorName: operatorName.isEmpty ? "Jorit" : operatorName,
            operatorRole: operatorRole.isEmpty ? "Hoofd Mycoloog" : operatorRole,
            batchId: selectedType == .batchTag ? batchName : nil
        )
    }

    private func saveDefaultProfileIfNeeded() {
        if selectedKind == .mycoLabPass && selectedType == .generalBadge {
            UserDefaults.standard.set(operatorName.isEmpty ? "Jorit" : operatorName, forKey: "mycolab_nfc_operator_name")
            UserDefaults.standard.set(operatorRole.isEmpty ? "Hoofd Mycoloog" : operatorRole, forKey: "mycolab_nfc_operator_role")
        }
    }

    private func buildCurrentRecord() -> MycoNFCWritableRecord {
        switch selectedKind {
        case .mycoLabPass:
            let p = makeCurrentPayload()
            return MycoNFCWritableRecord(kind: .mycoLabPass, primaryValue: p.badgeToken, payload: p)
        case .url, .text, .wifi, .mime:
            return MycoNFCWritableRecord(kind: selectedKind, primaryValue: primaryInput, secondaryValue: secondaryInput)
        }
    }

    private func studioField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
            .foregroundColor(.white)
    }

    private func infoRow(_ label: String, value: String, mono: Bool = false) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.caption)
                .foregroundColor(.white.opacity(0.6))
            Spacer()
            Text(value)
                .font(mono ? .system(size: 11, weight: .semibold, design: .monospaced) : .caption.bold())
                .foregroundColor(.white)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }

    private func toolCard(title: String, subtitle: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(color.opacity(0.18))
                        .frame(width: 42, height: 42)
                    Image(systemName: icon)
                        .foregroundColor(color)
                        .font(.headline)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.subheadline.bold()).foregroundColor(.white)
                    Text(subtitle).font(.caption2).foregroundColor(.white.opacity(0.65)).multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundColor(.white.opacity(0.35))
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.05)))
        }
        .buttonStyle(.plain)
    }

    private func passRow(title: String, subtitle: String, token: String, tapURL: String, payload: MycoNFCPayload) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.bold()).foregroundColor(.white)
                    Text(subtitle).font(.caption2).foregroundColor(.white.opacity(0.65))
                }
                Spacer()
                Text(token)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.cyan)
            }
            Text(tapURL)
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.white.opacity(0.6))
                .lineLimit(1)
            HStack(spacing: 10) {
                Button("Kopieer URL") {
                    UIPasteboard.general.string = tapURL
                    nfcManager.lastGeneratedTapURL = tapURL
                    nfcManager.lastStatusMessage = "✅ Tap-URL gekopieerd (\(token))."
                }
                .font(.caption2.bold())
                .foregroundColor(.cyan)

                Button("Simuleer Tap") {
                    nfcManager.simulateScan(payload: payload)
                }
                .font(.caption2.bold())
                .foregroundColor(.green)

                Spacer()

                Button("Verwijder") {
                    Task { _ = await nfcManager.deleteBadgeOnPi(token: token, store: store) }
                }
                .font(.caption2.bold())
                .foregroundColor(.red.opacity(0.85))
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.05)))
    }
}

// MARK: - Compact NFC Scan Pill for Dashboard / QuickDock
public struct MycoNFCQuickDockPill: View {
    @ObservedObject var nfcManager = MycoNFCManager.shared
    @EnvironmentObject var store: MycoStore
    
    public init() {}
    
    public var body: some View {
        Button {
            nfcManager.startScanning()
        } label: {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(nfcManager.isTentMaintenanceMode ? Color.orange : Color.cyan.opacity(0.2))
                        .frame(width: 24, height: 24)
                    
                    Image(systemName: nfcManager.isTentMaintenanceMode ? "tent.fill" : "wave.3.forward")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(nfcManager.isTentMaintenanceMode ? .black : .cyan)
                }
                
                VStack(alignment: .leading, spacing: 1) {
                    Text(nfcManager.isTentMaintenanceMode ? store.t(nl: "Onderhoud Actief", en: "Maintenance Active") : store.t(nl: "NFC Lab Pas", en: "NFC Lab Pass"))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white)
                    
                    Text(store.t(nl: "Scan badge", en: "Scan badge"))
                        .font(.system(size: 9))
                        .foregroundColor(.white.opacity(0.6))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(nfcManager.isTentMaintenanceMode ? Color.orange.opacity(0.2) : Color.white.opacity(0.08))
                    .overlay(
                        Capsule()
                            .stroke(nfcManager.isTentMaintenanceMode ? Color.orange : Color.cyan.opacity(0.3), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }
}
