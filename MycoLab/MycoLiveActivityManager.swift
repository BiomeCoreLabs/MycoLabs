//
//  MycoLiveActivityManager.swift
//  MycoLab
//
//  Manages ActivityKit Live Activities for Dynamic Island and Lock Screen.
//

import Foundation
#if canImport(ActivityKit) && !targetEnvironment(macCatalyst)
import ActivityKit
#endif
import SwiftUI
import Combine

@MainActor
public final class MycoLiveActivityManager: ObservableObject {
    public static let shared = MycoLiveActivityManager()
    
    @Published public private(set) var isActivityActive: Bool = false
    @Published public private(set) var activeTimerTitle: String? = nil
    @Published public private(set) var activeTimerEndDate: Date? = nil
    
    #if canImport(ActivityKit) && !targetEnvironment(macCatalyst)
    private var currentActivity: Activity<MycoLiveActivityAttributes>?
    #endif
    private var cancellables = Set<AnyCancellable>()
    
    private init() {
        listenToTimerNotifications()
    }
    
    private func listenToTimerNotifications() {
        NotificationCenter.default.publisher(for: NSNotification.Name("MycoLabStartLabTimerFromVoice"))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notif in
                guard let self = self else { return }
                if let userInfo = notif.userInfo,
                   let minutes = userInfo["minutes"] as? Int,
                   let title = userInfo["title"] as? String {
                    let endDate = Date().addingTimeInterval(Double(minutes * 60))
                    self.startTimerLiveActivity(title: title, endDate: endDate)
                }
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: NSNotification.Name("MycoLabStopLabTimerFromVoice"))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.clearActiveTimer()
            }
            .store(in: &cancellables)
    }
    
    // MARK: - Start or Update Live Activity
    public func startOrUpdateLiveActivity(
        batchName: String,
        phaseName: String,
        dayCount: Int,
        tempC: Double,
        humidityPct: Double,
        vpdKpa: Double,
        statusSummary: String? = nil,
        activeDeviceSummary: String? = nil,
        timerTitle: String? = nil,
        timerEndDate: Date? = nil
    ) {
        let isEng = MycoStore.shared?.isEnglish ?? true
        let resolvedStatus = statusSummary ?? (isEng ? "Optimal Grow Climate" : "Optimaal Kweekklimaat")
        let resolvedDevice = activeDeviceSummary ?? (isEng ? "Devices Standby" : "Apparaten Standby")
        #if canImport(ActivityKit) && !targetEnvironment(macCatalyst)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            return
        }
        
        let state = MycoLiveActivityAttributes.ContentState(
            tempC: tempC,
            humidityPct: humidityPct,
            vpdKpa: vpdKpa,
            statusSummary: resolvedStatus,
            activeDeviceSummary: resolvedDevice,
            timerTitle: timerTitle ?? self.activeTimerTitle,
            timerEndDate: timerEndDate ?? self.activeTimerEndDate
        )
        
        if let activity = currentActivity ?? Activity<MycoLiveActivityAttributes>.activities.first {
            self.currentActivity = activity
            Task {
                await activity.update(ActivityContent(state: state, staleDate: nil))
                self.isActivityActive = true
            }
        } else {
            let attributes = MycoLiveActivityAttributes(
                batchName: batchName,
                phaseName: phaseName,
                dayCount: dayCount
            )
            do {
                let activity = try Activity<MycoLiveActivityAttributes>.request(
                    attributes: attributes,
                    content: ActivityContent(state: state, staleDate: nil),
                    pushType: nil
                )
                self.currentActivity = activity
                self.isActivityActive = true
            } catch {
                print("⚠️ [MycoLiveActivityManager] Failed to start Live Activity: \(error.localizedDescription)")
            }
        }
        #else
        self.isActivityActive = true
        #endif
    }
    
    // MARK: - Timer Specific Trigger
    public func startTimerLiveActivity(title: String, endDate: Date) {
        self.activeTimerTitle = title
        self.activeTimerEndDate = endDate
        let isEng = MycoStore.shared?.isEnglish ?? true
        
        // Sync with existing climate snapshot if available
        let snapshot = MycoWidgetDataManager.shared.loadSnapshot()
        startOrUpdateLiveActivity(
            batchName: snapshot.topBatchName.isEmpty ? "MycoLab" : snapshot.topBatchName,
            phaseName: snapshot.topBatchPhase,
            dayCount: snapshot.topBatchDaysInPhase,
            tempC: snapshot.temperatureC,
            humidityPct: snapshot.humidityPct,
            vpdKpa: snapshot.vpdKpa,
            statusSummary: isEng ? "Timer active: \(title)" : "Timer actief: \(title)",
            activeDeviceSummary: isEng ? "Timer Running" : "Timer Lopende",
            timerTitle: title,
            timerEndDate: endDate
        )
    }
    
    public func clearActiveTimer() {
        self.activeTimerTitle = nil
        self.activeTimerEndDate = nil
        let isEng = MycoStore.shared?.isEnglish ?? true
        
        let snapshot = MycoWidgetDataManager.shared.loadSnapshot()
        startOrUpdateLiveActivity(
            batchName: snapshot.topBatchName.isEmpty ? "MycoLab" : snapshot.topBatchName,
            phaseName: snapshot.topBatchPhase,
            dayCount: snapshot.topBatchDaysInPhase,
            tempC: snapshot.temperatureC,
            humidityPct: snapshot.humidityPct,
            vpdKpa: snapshot.vpdKpa,
            statusSummary: isEng ? "Optimal Grow Climate" : "Optimaal Kweekklimaat",
            activeDeviceSummary: isEng ? "Devices Standby" : "Apparaten Standby",
            timerTitle: nil,
            timerEndDate: nil
        )
    }
    
    public func endLiveActivity() {
        #if canImport(ActivityKit) && !targetEnvironment(macCatalyst)
        Task {
            if let activity = currentActivity ?? Activity<MycoLiveActivityAttributes>.activities.first {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            self.currentActivity = nil
            self.isActivityActive = false
            self.activeTimerTitle = nil
            self.activeTimerEndDate = nil
        }
        #else
        self.isActivityActive = false
        self.activeTimerTitle = nil
        self.activeTimerEndDate = nil
        #endif
    }
}
