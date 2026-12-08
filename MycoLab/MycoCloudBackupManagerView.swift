//
//  MycoCloudBackupManagerView.swift
//  MycoLab
//
//  Visual iCloud & Cross-Device Backup Manager
//  Enables automatic iCloud sync, interactive snapshot selection,
//  and seamless 1-click restore or merge between iPhone, Mac, and iPad.
//

import SwiftUI
import AuthenticationServices

public struct MycoBackupSnapshot: Identifiable, Hashable, Sendable {
    public var id: String { filename }
    public let filename: String
    public let url: URL
    public let deviceOrigin: String // e.g. "iPhone 16 Pro", "Mac", "iCloud Kluis"
    public let date: Date
    public let projectsCount: Int
    public let devicesCount: Int
    public let strainsCount: Int
    public let suppliesCount: Int
    public let hasTuya: Bool
    public let isCloud: Bool
    public let sizeBytes: Int64

    public var formattedDate: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "nl_NL")
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: date)
    }

    public var relativeTimeString: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "nl_NL")
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    public var deviceIcon: String {
        let lower = deviceOrigin.lowercased()
        if lower.contains("mac") {
            return "laptopcomputer"
        } else if lower.contains("ipad") {
            return "ipad"
        } else if lower.contains("cloud") {
            return "icloud.fill"
        } else {
            return "iphone"
        }
    }
}

public struct MycoCloudBackupManagerSheet: View {
    @EnvironmentObject var store: MycoStore
    @Environment(\.dismiss) private var dismiss

    @State private var availableSnapshots: [MycoBackupSnapshot] = []
    @State private var isLoadingSnapshots: Bool = false
    @State private var selectedSnapshot: MycoBackupSnapshot? = nil
    @State private var showActionOptions: Bool = false
    @State private var showConfirmReplaceAlert: Bool = false
    @State private var showSuccessAlert: Bool = false
    @State private var alertTitle: String = ""
    @State private var alertMessage: String = ""
    @State private var isCreatingBackup: Bool = false

    public init() {}

    public var body: some View {
        NavigationStack {
            ZStack {
                MycoTheme.bg.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 20) {
                        // 1. iCloud & Apple ID Account Status Card
                        appleAccountCard

                        // 2. Fast Recommended Actions
                        recommendedActionsCard

                        // 3. Available Backups List Header
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(store.t(nl: "Beschikbare Back-ups & Snapshots", en: "Available Backups & Snapshots"))
                                    .font(.headline.bold())
                                    .foregroundColor(.white)
                                Text(store.t(
                                    nl: "\(availableSnapshots.count) back-up(s) gevonden op iCloud en lokale opslag",
                                    en: "\(availableSnapshots.count) backup(s) found in iCloud and local storage"
                                ))
                                .font(.caption)
                                .foregroundColor(MycoTheme.textSecondary)
                            }
                            Spacer()
                            Button {
                                refreshSnapshots()
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.subheadline.bold())
                                    .foregroundColor(MycoTheme.accent)
                                    .padding(8)
                                    .background(Circle().fill(Color.white.opacity(0.08)))
                            }
                        }
                        .padding(.horizontal)

                        // 4. Backups List
                        if isLoadingSnapshots {
                            ProgressView()
                                .tint(MycoTheme.accent)
                                .padding(.vertical, 40)
                        } else if availableSnapshots.isEmpty {
                            emptyBackupsView
                        } else {
                            VStack(spacing: 12) {
                                ForEach(Array(availableSnapshots.enumerated()), id: \.element.id) { index, snapshot in
                                    backupRow(snapshot: snapshot, isNewest: index == 0)
                                }
                            }
                            .padding(.horizontal)
                        }
                    }
                    .padding(.vertical, 16)
                }
            }
            .navigationTitle(store.t(nl: "iCloud Back-up & Herstel", en: "iCloud Backup & Restore"))
            #if !targetEnvironment(macCatalyst)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(store.t(nl: "Sluit", en: "Close")) {
                        dismiss()
                    }
                    .foregroundColor(MycoTheme.accent)
                }
            }
            .onAppear {
                refreshSnapshots()
            }
            .confirmationDialog(
                selectedSnapshot?.deviceOrigin ?? store.t(nl: "Back-up Opties", en: "Backup Options"),
                isPresented: $showActionOptions,
                titleVisibility: .visible
            ) {
                if let snap = selectedSnapshot {
                    Button(store.t(nl: "🔀 Samenvoegen met Huidige Staat (Aanbevolen)", en: "🔀 Merge with Current State (Recommended)")) {
                        mergeSnapshot(snap)
                    }

                    Button(store.t(nl: "🔄 Volledig Herstellen (Vervang Lokaal)", en: "🔄 Full Restore (Replace Local)"), role: .destructive) {
                        showConfirmReplaceAlert = true
                    }

                    Button(store.t(nl: "Annuleer", en: "Cancel"), role: .cancel) {}
                }
            } message: {
                if let snap = selectedSnapshot {
                    Text(store.t(
                        nl: "Gemaakt op \(snap.formattedDate) (\(snap.relativeTimeString)). Bevat \(snap.projectsCount) projecten en \(snap.devicesCount) apparaten.",
                        en: "Created on \(snap.formattedDate) (\(snap.relativeTimeString)). Contains \(snap.projectsCount) projects and \(snap.devicesCount) devices."
                    ))
                }
            }
            .alert(store.t(nl: "Weet je het zeker?", en: "Are you sure?"), isPresented: $showConfirmReplaceAlert) {
                Button(store.t(nl: "Ja, Vervang Alles", en: "Yes, Replace Everything"), role: .destructive) {
                    if let snap = selectedSnapshot {
                        replaceWithSnapshot(snap)
                    }
                }
                Button(store.t(nl: "Annuleer", en: "Cancel"), role: .cancel) {}
            } message: {
                Text(store.t(
                    nl: "Je huidige lokale gegevens worden 1-op-1 vervangen door deze back-up. Wil je doorgaan?",
                    en: "Your current local data will be replaced 1-to-1 with this backup. Do you want to continue?"
                ))
            }
            .alert(alertTitle, isPresented: $showSuccessAlert) {
                Button("OK", role: .cancel) {
                    refreshSnapshots()
                }
            } message: {
                Text(alertMessage)
            }
        }
    }

    // MARK: - Apple Account Card
    private var appleAccountCard: some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(store.appleUser != nil ? Color.green.opacity(0.15) : Color.blue.opacity(0.15))
                        .frame(width: 48, height: 48)

                    Image(systemName: store.appleUser != nil ? "checkmark.icloud.fill" : "icloud.fill")
                        .font(.system(size: 24))
                        .foregroundColor(store.appleUser != nil ? MycoTheme.green : MycoTheme.accent)
                }

                VStack(alignment: .leading, spacing: 3) {
                    appleUserInfoView
                }
                Spacer()
            }

            appleSignInSection
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.white.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Color.white.opacity(0.1), lineWidth: 1)
                )
        )
        .padding(.horizontal)
    }

    @ViewBuilder
    private var appleUserInfoView: some View {
        if let user = store.appleUser {
            Text(user.displayName.isEmpty ? "Apple ID Gebruiker" : user.displayName)
                .font(.headline.bold())
                .foregroundColor(.white)
            HStack(spacing: 6) {
                Circle().fill(MycoTheme.green).frame(width: 7, height: 7)
                Text(store.t(nl: "Ingelogd via iCloud Sync", en: "Logged in via iCloud Sync"))
                    .font(.caption)
                    .foregroundColor(MycoTheme.green)
            }
        } else {
            Text(store.t(nl: "Niet Ingelogd met Apple ID", en: "Not Signed in with Apple ID"))
                .font(.headline.bold())
                .foregroundColor(.white)
            Text(store.t(nl: "Log in om automatisch te synchroniseren tussen je Mac en iPhone.", en: "Sign in to automatically sync between your Mac and iPhone."))
                .font(.caption)
                .foregroundColor(MycoTheme.textSecondary)
        }
    }

    @ViewBuilder
    private var appleSignInSection: some View {
        if store.appleUser == nil {
            SignInWithAppleButton(
                onRequest: handleAppleSignInRequest,
                onCompletion: handleAppleSignInCompletion
            )
            .signInWithAppleButtonStyle(.white)
            .frame(height: 44)
            .cornerRadius(10)
        }
    }

    private func handleAppleSignInRequest(_ request: ASAuthorizationAppleIDRequest) {
        request.requestedScopes = [.fullName, .email]
    }

    private func handleAppleSignInCompletion(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .success(let authResults):
            if let appleIDCredential = authResults.credential as? ASAuthorizationAppleIDCredential {
                let profile = AppleUserProfile(
                    userIdentifier: appleIDCredential.user,
                    givenName: appleIDCredential.fullName?.givenName,
                    familyName: appleIDCredential.fullName?.familyName,
                    email: appleIDCredential.email
                )
                store.saveAppleUser(profile)
                refreshSnapshots()
            }
        case .failure(let error):
            print("[iCloudBackup] Fout bij Apple login: \(error.localizedDescription)")
        }
    }

    // MARK: - Recommended Actions Card
    private var recommendedActionsCard: some View {
        VStack(spacing: 10) {
            Button {
                autoMergeLatestBackup()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "bolt.horizontal.circle.fill")
                        .font(.title3)
                        .foregroundColor(.white)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.t(nl: "Automatisch Samenvoegen (Aanbevolen)", en: "Auto-Merge (Recommended)"))
                            .font(.subheadline.bold())
                            .foregroundColor(.white)
                        Text(store.t(
                            nl: "Voegt direct nieuwste timer-instellingen en projecten samen zonder dataverlies",
                            en: "Instantly merges newest timer settings and projects without data loss"
                        ))
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.8))
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.bold())
                        .foregroundColor(.white.opacity(0.7))
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(
                            LinearGradient(
                                colors: [MycoTheme.accent, MycoTheme.green.opacity(0.8)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                )
            }
            .buttonStyle(.plain)

            Button {
                createNewSnapshot()
            } label: {
                HStack(spacing: 10) {
                    if isCreatingBackup {
                        ProgressView().tint(MycoTheme.accent)
                    } else {
                        Image(systemName: "icloud.and.arrow.up.fill")
                            .font(.subheadline.bold())
                            .foregroundColor(MycoTheme.accent)
                    }
                    Text(store.t(nl: "Maak Nu Nieuwe Snapshot (Nu Opslaan)", en: "Create New Snapshot (Save Now)"))
                        .font(.subheadline.bold())
                        .foregroundColor(.white)
                    Spacer()
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color.white.opacity(0.06))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(Color.white.opacity(0.12), lineWidth: 1)
                        )
                )
            }
            .buttonStyle(.plain)
            .disabled(isCreatingBackup)
        }
        .padding(.horizontal)
    }

    // MARK: - Backup Row
    private func backupRow(snapshot: MycoBackupSnapshot, isNewest: Bool) -> some View {
        Button {
            selectedSnapshot = snapshot
            showActionOptions = true
        } label: {
            HStack(spacing: 14) {
                // Device Icon
                ZStack {
                    Circle()
                        .fill(isNewest ? MycoTheme.green.opacity(0.15) : Color.white.opacity(0.08))
                        .frame(width: 44, height: 44)
                    Image(systemName: snapshot.deviceIcon)
                        .font(.system(size: 20))
                        .foregroundColor(isNewest ? MycoTheme.green : .white)
                }

                // Info
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(snapshot.deviceOrigin)
                            .font(.subheadline.bold())
                            .foregroundColor(.white)

                        if isNewest {
                            Text(store.t(nl: "Meest Recent", en: "Latest"))
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(MycoTheme.green.opacity(0.25)))
                                .foregroundColor(MycoTheme.green)
                        }
                    }

                    Text(snapshot.formattedDate)
                        .font(.caption)
                        .foregroundColor(MycoTheme.textSecondary)

                    // Summary Badges
                    HStack(spacing: 6) {
                        badgeView(icon: "bolt.fill", text: "\(snapshot.devicesCount) app.")
                        badgeView(icon: "shippingbox.fill", text: "\(snapshot.projectsCount) batch")
                        if snapshot.hasTuya {
                            badgeView(icon: "wifi", text: "Tuya")
                        }
                    }
                    .padding(.top, 2)
                }

                Spacer()

                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundColor(MycoTheme.textSecondary)
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.white.opacity(0.04))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(isNewest ? MycoTheme.green.opacity(0.3) : Color.white.opacity(0.08), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func badgeView(icon: String, text: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 9))
            Text(text)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Capsule().fill(Color.white.opacity(0.08)))
        .foregroundColor(Color.white.opacity(0.8))
    }

    // MARK: - Empty State
    private var emptyBackupsView: some View {
        VStack(spacing: 12) {
            Image(systemName: "icloud.slash")
                .font(.system(size: 40))
                .foregroundColor(MycoTheme.textSecondary.opacity(0.6))
            Text(store.t(nl: "Nog Geen Back-ups Gevonden", en: "No Backups Found Yet"))
                .font(.subheadline.bold())
                .foregroundColor(.white)
            Text(store.t(
                nl: "Tik hierboven op 'Maak Nu Nieuwe Snapshot' om je huidige lab-configuratie direct veilig op te slaan.",
                en: "Tap 'Create New Snapshot' above to securely back up your current lab setup."
            ))
            .font(.caption)
            .foregroundColor(MycoTheme.textSecondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 30)
        }
        .padding(.vertical, 40)
    }

    // MARK: - Logic Actions
    private func refreshSnapshots() {
        isLoadingSnapshots = true
        Task { @MainActor in
            let list = store.listAvailableBackups()
            self.availableSnapshots = list
            self.isLoadingSnapshots = false
        }
    }

    private func createNewSnapshot() {
        isCreatingBackup = true
        let gen = UIImpactFeedbackGenerator(style: .medium)
        gen.impactOccurred()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            let res = store.createBackupSnapshot(label: nil)
            self.isCreatingBackup = false
            if res.success {
                self.alertTitle = store.t(nl: "Snapshot Opgeslagen", en: "Snapshot Saved")
                self.alertMessage = res.message
                self.showSuccessAlert = true
            }
        }
    }

    private func autoMergeLatestBackup() {
        if let newest = availableSnapshots.first {
            mergeSnapshot(newest)
        } else {
            let gen = UINotificationFeedbackGenerator()
            gen.notificationOccurred(.warning)
            alertTitle = store.t(nl: "Geen Back-up", en: "No Backup")
            alertMessage = store.t(nl: "Er is nog geen eerdere back-up om mee samen te voegen. Maak eerst een snapshot aan.", en: "There is no backup to merge with yet. Please create a snapshot first.")
            showSuccessAlert = true
        }
    }

    private func mergeSnapshot(_ snap: MycoBackupSnapshot) {
        let res = store.restoreSpecificBackup(snapshot: snap, replaceAll: false)
        let gen = UINotificationFeedbackGenerator()
        if res.success {
            gen.notificationOccurred(.success)
            alertTitle = store.t(nl: "Succesvol Samengevoegd", en: "Successfully Merged")
            alertMessage = res.message
        } else {
            gen.notificationOccurred(.error)
            alertTitle = store.t(nl: "Fout bij Samenvoegen", en: "Merge Error")
            alertMessage = res.message
        }
        showSuccessAlert = true
    }

    private func replaceWithSnapshot(_ snap: MycoBackupSnapshot) {
        let res = store.restoreSpecificBackup(snapshot: snap, replaceAll: true)
        let gen = UINotificationFeedbackGenerator()
        if res.success {
            gen.notificationOccurred(.success)
            alertTitle = store.t(nl: "Back-up Hersteld", en: "Backup Restored")
            alertMessage = res.message
        } else {
            gen.notificationOccurred(.error)
            alertTitle = store.t(nl: "Fout bij Herstellen", en: "Restore Error")
            alertMessage = res.message
        }
        showSuccessAlert = true
    }
}
