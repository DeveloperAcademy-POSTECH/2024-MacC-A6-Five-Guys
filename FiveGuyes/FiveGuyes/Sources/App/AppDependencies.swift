//
//  AppDependencies.swift
//  FiveGuyes
//
//  Created by zaehorang on 2/12/26.
//

import Foundation
import Observation
import SwiftData

import FGNetwork

@MainActor
@Observable
final class AppDependencies {
    private static let defaultBundleIdentifier = "com.zaehorang.FiveGuyes"
    private static let migrationStoreScope = "mainStore"

    let readingLibraryUseCase: any ReadingLibraryUsing
    let homeNotificationUseCase: any HomeNotificationUsing
    let dailyReadingUseCase: any DailyReadingUsing
    let bookCompletionUseCase: any BookCompletionUsing
    let readingPlanUseCase: any ReadingPlanUsing
    let readingGoalMetricsUseCase: any ReadingGoalMetricsUsing
    let bookRegistrationUseCase: any BookRegistrationUsing
    let notificationSettingUseCase: any NotificationSettingUsing
    let notificationService: any NotificationManaging
    let notiSettingsStore: any NotificationSettingsStoring
    let systemSettingsOpener: any SystemSettingsOpening
    let bookSearchUseCase: any BookSearchUsing

    init(modelContainer: ModelContainer) {
        let repo = Self.makeSwiftDataRepo(modelContainer: modelContainer)

        let analyticsLogger = FirebaseAnalyticsEventLogger()
        let latestReadingDayStore = UserDefaultsLatestReadingDayStore()
        let readingDateProvider = DefaultReadingDateProvider(
            latestDayStore: latestReadingDayStore,
            analyticsLogger: analyticsLogger
        )
        let readingTimeZoneProvider = SystemReadingTimeZoneProvider()
        let notiSettingsStore = UserDefaultsNotificationSettingsStore()
        let systemSettingsOpener = SystemSettingsManager()
        let notificationService = NotificationManager(
            todayProvider: readingDateProvider,
            settingsStore: notiSettingsStore
        )
        let notificationSettingUseCase = NotificationSettingUseCase(
            notificationService: notificationService,
            systemSettingsOpener: systemSettingsOpener,
            settingsStore: notiSettingsStore
        )
        let homeNotificationUseCase = HomeNotificationUseCase(
            notificationScheduler: notificationService
        )
        let scheduleCalculator = ReadingScheduleCalculator()
        let readingGoalMetricsUseCase = ReadingGoalMetricsUseCase()

        let fetchReadingBooksUseCase = FetchReadingBooksUseCase(repo: repo)
        let fetchCompletedBooksUseCase = FetchCompletedBooksUseCase(repo: repo)
        let deleteBookUseCase = DeleteBookUseCase(
            repo: repo,
            notificationScheduler: notificationService
        )
        let rescheduleOnAppOpenUseCase = RescheduleOnAppOpenUseCase(
            repo: repo,
            scheduleCalculator: scheduleCalculator,
            timeZoneProvider: readingTimeZoneProvider
        )
        let registerBookUseCase = RegisterBookUseCase(
            repo: repo,
            notificationScheduler: notificationService,
            scheduleCalculator: scheduleCalculator,
            timeZoneProvider: readingTimeZoneProvider,
            analyticsLogger: analyticsLogger
        )
        let recordReadingUseCase = RecordReadingUseCase(
            repo: repo,
            notificationScheduler: notificationService,
            scheduleCalculator: scheduleCalculator,
            timeZoneProvider: readingTimeZoneProvider,
            analyticsLogger: analyticsLogger
        )
        let completeBookUseCase = CompleteBookUseCase(
            repo: repo,
            notificationScheduler: notificationService,
            analyticsLogger: analyticsLogger
        )
        let updateCompletionReviewUseCase = UpdateCompletionReviewUseCase(repo: repo)
        let updateReadingPlanUseCase = UpdateReadingPlanUseCase(
            repo: repo,
            notificationScheduler: notificationService,
            scheduleCalculator: scheduleCalculator,
            timeZoneProvider: readingTimeZoneProvider
        )

        self.readingLibraryUseCase = ReadingLibraryUseCase(
            fetchReadingBooksUseCase: fetchReadingBooksUseCase,
            fetchCompletedBooksUseCase: fetchCompletedBooksUseCase,
            deleteBookUseCase: deleteBookUseCase,
            rescheduleOnAppOpenUseCase: rescheduleOnAppOpenUseCase,
            todayProvider: readingDateProvider,
            latestDayStore: latestReadingDayStore
        )
        self.homeNotificationUseCase = homeNotificationUseCase
        self.dailyReadingUseCase = DailyReadingUseCase(
            recordReadingUseCase: recordReadingUseCase,
            todayProvider: readingDateProvider
        )
        self.bookCompletionUseCase = BookCompletionUseCase(
            completeBookUseCase: completeBookUseCase,
            updateCompletionReviewUseCase: updateCompletionReviewUseCase,
            todayProvider: readingDateProvider
        )
        self.readingPlanUseCase = ReadingPlanUseCase(
            updateReadingPlanUseCase: updateReadingPlanUseCase,
            scheduleCalculator: scheduleCalculator,
            todayProvider: readingDateProvider
        )
        self.readingGoalMetricsUseCase = readingGoalMetricsUseCase
        self.bookRegistrationUseCase = BookRegistrationUseCase(
            registerBookUseCase: registerBookUseCase
        )
        self.notificationSettingUseCase = notificationSettingUseCase
        self.notificationService = notificationService
        self.notiSettingsStore = notiSettingsStore
        self.systemSettingsOpener = systemSettingsOpener
        self.bookSearchUseCase = Self.makeBookSearchUseCase()
    }

    private static func makeSwiftDataRepo(modelContainer: ModelContainer) -> SwiftDataBookRepo {
        let migrationCompletionKey = Self.makeMigrationCompletionKey()
        let migrationLogger = SystemMigrationDiagnosticLogger()
        let repo = SwiftDataBookRepo(
            modelContainer: modelContainer,
            migrationUserDefaults: .standard,
            migrationCompletionKey: migrationCompletionKey,
            migrationLogger: migrationLogger
        )

        Self.prewarmMigration(
            repo: repo,
            migrationLogger: migrationLogger,
            migrationCompletionKey: migrationCompletionKey
        )

        return repo
    }

    private static func makeBookSearchUseCase() -> any BookSearchUsing {
        let httpClient = URLSessionHTTPClient()
        let apiKeyStore = BundleAPIKeyStore()
        let bookSearchProvider = KakaoBookSearchProvider(
            httpClient: httpClient,
            apiKeyProvider: apiKeyStore
        )
        let bookPageCountProvider = NationalLibraryPageCountProvider(
            httpClient: httpClient,
            apiKeyProvider: apiKeyStore
        )
        return BookSearchUseCase(
            bookSearchProvider: bookSearchProvider,
            bookPageCountProvider: bookPageCountProvider
        )
    }

    private static func makeMigrationCompletionKey() -> String {
        let bundleIdentifier = Bundle.main.bundleIdentifier ?? defaultBundleIdentifier
        return "\(bundleIdentifier).\(migrationStoreScope).\(SwiftDataBookRepo.migrationCompletionVersionKey)"
    }

    private static func prewarmMigration(
        repo: SwiftDataBookRepo,
        migrationLogger: any MigrationDiagnosticLogging,
        migrationCompletionKey: String
    ) {
        do {
            try repo.prewarmReadingRecordKeyMigrationIfNeeded()
        } catch {
            migrationLogger.logFailure(
                stage: .prewarm,
                migrationKeyScope: migrationCompletionKey,
                error: error,
                didMutate: nil
            )
        }
    }
}
