//
//  FiveGuyesApp.swift
//  FiveGuyes
//
//  Created by zaehorang on 10/3/24.
//

import AdSupport
import AppTrackingTransparency
import SwiftData
import SwiftUI

import FirebaseAnalytics
import FirebaseCore

@MainActor
@main
struct FiveGuyesApp: App {
    typealias SDUserBook = UserBookSchemaV2.UserBookV2

    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var container: ModelContainer
    @Environment(\.scenePhase) private var scenePhase
    @State private var dependencies: AppDependencies

    init() {
        do {
            // 기본값이면 iCloud 권한이 있는 앱에서 SwiftData가 저장소를 직접 동기화하려다 앱이 종료된다.
            let modelContainer = try ModelContainer(
                for: SDUserBook.self,
                configurations: ModelConfiguration(cloudKitDatabase: .none)
            )
            self.container = modelContainer
            _dependencies = State(initialValue: AppDependencies(
                modelContainer: modelContainer,
                cloudBackupEngine: Self.makeCloudBackupEngine()
            ))
        } catch {
            fatalError("Failed to initialize model container.")
        }
    }

    var body: some Scene {
        WindowGroup {
            NavigationRootView(appDependencies: dependencies)
                .environment(dependencies)
                .modelContainer(container)
        }
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .active:
                Task { await dependencies.cloudBackupUseCase.refresh() }
            case .background:
                // Task로 미루면 시간을 요청하기 전에 iOS가 앱을 멈출 수 있다.
                dependencies.cloudBackupUseCase.uploadBeforeSuspension()
            default:
                break
            }
        }
    }

    private static func makeCloudBackupEngine() -> (any BookBackupEngine)? {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return nil }
        return CloudKitBookBackupEngine(bundle: .main)
    }
}

// MARK: - AppDelegate class
class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let decision = AppLaunchPolicy.decide(makeLaunchEnvironment())

        if decision.shouldConfigureFirebase {
            FirebaseApp.configure()
        }

        if let isCollectionEnabled = decision.analyticsCollectionOverride {
            Analytics.setAnalyticsCollectionEnabled(isCollectionEnabled)
        }

        if decision.shouldRequestTracking {
            Task {
                await requestTrackingAuthorization()
            }
        }
        return true
    }

    private func makeLaunchEnvironment() -> AppLaunchPolicy.Environment {
        #if DEBUG
        return AppLaunchPolicy.Environment(
            isDebugBuild: true,
            // 테스트 러너가 호스트 앱에 넣어 주는 키. 값은 빈 문자열이므로 존재 여부만 본다.
            isRunningTests: ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil,
            hasFirebaseConfig: Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil,
            isAnalyticsDebugRequested: ProcessInfo.processInfo.arguments.contains("-FIRDebugEnabled")
        )
        #else
        return AppLaunchPolicy.Environment(
            isDebugBuild: false,
            isRunningTests: false,
            hasFirebaseConfig: true,
            isAnalyticsDebugRequested: false
        )
        #endif
    }

    /// 비동기 추적 권한 요청 함수
    private func requestTrackingAuthorization() async {
        do {
            try await Task.sleep(nanoseconds: 500_000_000) // 0.5초 = 500,000,000 나노초
        } catch {
            print(error)
        }

        if ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
            await ATTrackingManager.requestTrackingAuthorization()
        }
    }
}
