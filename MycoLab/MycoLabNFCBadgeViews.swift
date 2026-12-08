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
                        
                        // MARK: - Tent Onderhoudsmodus (Airlock Switch)
                        tentAirlockMaintenanceCard
                        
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
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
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

// MARK: - NFC Tag Programmer Studio Sheet
public struct MycoNFCProgrammerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var nfcManager = MycoNFCManager.shared
    @EnvironmentObject var store: MycoStore
    
    @State private var selectedType: MycoNFCPayloadType = .generalBadge
    @State private var operatorName: String = ""
    @State private var operatorRole: String = ""
    @State private var batchName: String = "Golden Teacher (Batch #01)"
    
    public init() {}
    
    public var body: some View {
        NavigationView {
            ZStack {
                Color(red: 0.05, green: 0.07, blue: 0.11)
                    .ignoresSafeArea()
                
                ScrollView {
                    VStack(spacing: 22) {
                        
                        // Header Banner
                        VStack(spacing: 6) {
                            Image(systemName: "wave.3.forward.circle.fill")
                                .font(.system(size: 46))
                                .foregroundColor(.cyan)
                                .shadow(color: .cyan.opacity(0.4), radius: 8)
                            
                            Text(store.t(nl: "NFC Tag Programmer Studio", en: "NFC Tag Programmer Studio"))
                                .font(.title3.bold())
                                .foregroundColor(.white)
                            
                            Text(store.t(
                                nl: "Schrijf universele NDEF data naar elke standaard NFC tag, sticker of pas (NTAG213 / NTAG215 / Mifare).",
                                en: "Write universal NDEF data to any standard NFC tag, sticker or badge (NTAG213 / NTAG215 / Mifare)."
                            ))
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.65))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 10)
                        }
                        .padding(.top, 10)
                        
                        // Kies Type Tag
                        VStack(alignment: .leading, spacing: 10) {
                            Text(store.t(nl: "WAT WIL JE PROGRAMMEREN?", en: "WHAT DO YOU WANT TO PROGRAM?"))
                                .font(.caption.bold())
                                .foregroundColor(.white.opacity(0.5))
                            
                            ForEach(MycoNFCPayloadType.allCases, id: \.self) { type in
                                Button {
                                    selectedType = type
                                } label: {
                                    HStack(spacing: 12) {
                                        ZStack {
                                            Circle()
                                                .fill(selectedType == type ? Color.cyan.opacity(0.2) : Color.white.opacity(0.06))
                                                .frame(width: 36, height: 36)
                                            Image(systemName: type.icon)
                                                .font(.system(size: 16))
                                                .foregroundColor(selectedType == type ? .cyan : .white.opacity(0.7))
                                        }
                                        
                                        Text(type.localizedTitle)
                                            .font(.subheadline.bold())
                                            .foregroundColor(.white)
                                        
                                        Spacer()
                                        
                                        if selectedType == type {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundColor(.cyan)
                                        }
                                    }
                                    .padding(12)
                                    .background(
                                        RoundedRectangle(cornerRadius: 14)
                                            .fill(selectedType == type ? Color.cyan.opacity(0.1) : Color.white.opacity(0.04))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 14)
                                                    .stroke(selectedType == type ? Color.cyan : Color.white.opacity(0.08), lineWidth: 1)
                                            )
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        
                        // Custom Velden gebaseerd op Type
                        VStack(alignment: .leading, spacing: 12) {
                            if selectedType == .generalBadge {
                                Text(store.t(nl: "OPERATOR GEGEVENS", en: "OPERATOR DETAILS"))
                                    .font(.caption.bold())
                                    .foregroundColor(.white.opacity(0.5))
                                
                                TextField(store.t(nl: "Naam Operator (bijv. Jorit)", en: "Operator Name (e.g. Jorit)"), text: $operatorName)
                                    .textFieldStyle(.plain)
                                    .padding(12)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
                                    .foregroundColor(.white)
                                
                                TextField(store.t(nl: "Rol (bijv. Hoofd Mycoloog)", en: "Role (e.g. Head Mycologist)"), text: $operatorRole)
                                    .textFieldStyle(.plain)
                                    .padding(12)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
                                    .foregroundColor(.white)
                            } else if selectedType == .batchTag {
                                Text(store.t(nl: "SUBSTRAATPOT / BATCH NAAM", en: "JAR / BATCH NAME"))
                                    .font(.caption.bold())
                                    .foregroundColor(.white.opacity(0.5))
                                
                                TextField(store.t(nl: "Batch of soortnaam", en: "Batch or strain name"), text: $batchName)
                                    .textFieldStyle(.plain)
                                    .padding(12)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
                                    .foregroundColor(.white)
                            }
                        }
                        
                        // Schrijf Knop
                        Button {
                            let payload = MycoNFCPayload(
                                type: selectedType,
                                operatorName: operatorName.isEmpty ? "Jorit" : operatorName,
                                operatorRole: operatorRole.isEmpty ? "Hoofd Mycoloog" : operatorRole,
                                batchId: selectedType == .batchTag ? batchName : nil
                            )
                            
                            // Bewaar standaard profiel
                            if selectedType == .generalBadge {
                                UserDefaults.standard.set(payload.operatorName, forKey: "mycolab_nfc_operator_name")
                                UserDefaults.standard.set(payload.operatorRole, forKey: "mycolab_nfc_operator_role")
                            }
                            
                            nfcManager.startWriting(payload: payload)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "wave.3.forward")
                                    .font(.headline)
                                Text(store.t(nl: "Schrijf naar NFC Tag / Pas", en: "Write to NFC Tag / Badge"))
                                    .font(.headline.bold())
                            }
                            .foregroundColor(.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(
                                RoundedRectangle(cornerRadius: 16)
                                    .fill(
                                        LinearGradient(
                                            colors: [Color.cyan, Color.green],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .shadow(color: Color.cyan.opacity(0.4), radius: 10, y: 4)
                            )
                        }
                        .padding(.top, 10)
                        
                        Spacer(minLength: 40)
                    }
                    .padding(20)
                }
            }
            .navigationTitle(store.t(nl: "NFC Programmer", en: "NFC Programmer"))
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
            let savedName = UserDefaults.standard.string(forKey: "mycolab_nfc_operator_name") ?? "Jorit"
            let savedRole = UserDefaults.standard.string(forKey: "mycolab_nfc_operator_role") ?? "Hoofd Mycoloog / Lab Master"
            self.operatorName = savedName
            self.operatorRole = savedRole
        }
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
