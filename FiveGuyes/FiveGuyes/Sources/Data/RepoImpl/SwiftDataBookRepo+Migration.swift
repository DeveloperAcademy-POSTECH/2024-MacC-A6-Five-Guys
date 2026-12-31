//
//  SwiftDataBookRepo+Migration.swift
//  FiveGuyes
//
//  Created by zaehorang on 2/17/26.
//

import Foundation
import SwiftData

extension SwiftDataBookRepo {
    /// 저장된 읽기 기록의 값(쪽수, `timeZoneID`)과 설정의 날짜 키를 정리합니다.
    ///
    /// 기록의 날짜 키는 옮기지 않습니다. 배포한 모든 버전이 키를 기기 시간대의 독서일로 저장했고,
    /// `lastReadDate`를 지금 시간대로 다시 계산해 키와 비교하면 시간대가 바뀔 때 멀쩡한 기록이 하루 옮겨집니다(ADR-0010).
    static func runMigrationPipelineIfNeeded(using dependencies: MigrationDependencies) throws {
        let swiftDataBooks = try fetchBooksForMigration(using: dependencies)
        let shouldForceRecordRemediation = shouldRunReadingRecordKeyRemediation(in: swiftDataBooks)
        let shouldForceSettingsRemediation = shouldRunSettingsDateKeyRemediation(in: swiftDataBooks)

        try migrateReadingRecordKeysIfNeeded(
            books: swiftDataBooks,
            forceRemediation: shouldForceRecordRemediation,
            dependencies: dependencies
        )
        try migrateSettingsDateKeysIfNeeded(
            books: swiftDataBooks,
            forceRemediation: shouldForceSettingsRemediation,
            dependencies: dependencies
        )
    }

    private static func migrateReadingRecordKeysIfNeeded(
        books swiftDataBooks: [SDUserBook],
        forceRemediation: Bool,
        dependencies: MigrationDependencies
    ) throws {
        let wasCompleted = isReadingRecordMigrationCompleted(using: dependencies)
        guard forceRemediation || !wasCompleted else { return }

        var hasMutatedAnyBook = false

        for swiftDataBook in swiftDataBooks {
            let migration = ReadingRecordKeyMigrationV1(
                records: swiftDataBook.readingProgress.readingRecords
            )

            if migration.didMutate {
                swiftDataBook.readingProgress.readingRecords = migration.migratedRecords
                hasMutatedAnyBook = true
            }
        }

        if hasMutatedAnyBook {
            do {
                try dependencies.modelContext.save()
            } catch {
                dependencies.migrationLogger.logFailure(
                    stage: .recordKeyMigration,
                    migrationKeyScope: dependencies.migrationCompletionKey,
                    error: error,
                    didMutate: true
                )
                throw RepoError.fetchFailed
            }
        }

        if !wasCompleted {
            markReadingRecordMigrationCompleted(using: dependencies)
        }
    }

    private static func isReadingRecordMigrationCompleted(using dependencies: MigrationDependencies) -> Bool {
        if dependencies.migrationUserDefaults.bool(forKey: dependencies.migrationCompletionKey) {
            return true
        }

        guard dependencies.migrationCompletionKey != Self.migrationCompletionVersionKey else {
            return false
        }

        if dependencies.migrationUserDefaults.bool(forKey: Self.migrationCompletionVersionKey) {
            dependencies.migrationUserDefaults.set(true, forKey: dependencies.migrationCompletionKey)
            return true
        }

        return false
    }

    private static func markReadingRecordMigrationCompleted(using dependencies: MigrationDependencies) {
        dependencies.migrationUserDefaults.set(true, forKey: dependencies.migrationCompletionKey)
    }

    /// `UserSettings`의 DateKey 병행 필드를 1회 백필합니다.
    ///
    /// 기존 Date 데이터는 유지하고, key 필드만 채워 source-of-truth를 점진 전환합니다.
    private static func migrateSettingsDateKeysIfNeeded(
        books swiftDataBooks: [SDUserBook],
        forceRemediation: Bool,
        dependencies: MigrationDependencies
    ) throws {
        let wasCompleted = dependencies.migrationUserDefaults.bool(forKey: dependencies.settingsDateKeyMigrationCompletionKey)
        guard forceRemediation || !wasCompleted else { return }

        var hasMutatedAnyBook = false

        for swiftDataBook in swiftDataBooks {
            let settings = swiftDataBook.userSettings
            let migration = UserSettingsDateKeyMigrationV1(settings: settings)

            if migration.didMutate {
                settings.startDateKey = migration.startDateKey
                settings.targetEndDateKey = migration.targetEndDateKey
                settings.nonReadingDayKeys = migration.nonReadingDayKeys
                hasMutatedAnyBook = true
            }
        }

        if hasMutatedAnyBook {
            do {
                try dependencies.modelContext.save()
            } catch {
                dependencies.migrationLogger.logFailure(
                    stage: .settingsBackfill,
                    migrationKeyScope: dependencies.settingsDateKeyMigrationCompletionKey,
                    error: error,
                    didMutate: true
                )
                throw RepoError.fetchFailed
            }
        }

        if !wasCompleted {
            dependencies.migrationUserDefaults.set(true, forKey: dependencies.settingsDateKeyMigrationCompletionKey)
        }
    }

    private static func fetchBooksForMigration(using dependencies: MigrationDependencies) throws -> [SDUserBook] {
        do {
            return try dependencies.modelContext.fetch(FetchDescriptor<SDUserBook>())
        } catch {
            dependencies.migrationLogger.logFailure(
                stage: .fetch,
                migrationKeyScope: "\(dependencies.migrationCompletionKey),\(dependencies.settingsDateKeyMigrationCompletionKey)",
                error: error,
                didMutate: nil
            )
            throw RepoError.fetchFailed
        }
    }

    /// completion flag가 true여도 정리할 값이 다시 들어오면 보정 모드로 재실행한다.
    private static func shouldRunReadingRecordKeyRemediation(in books: [SDUserBook]) -> Bool {
        books.contains { swiftDataBook in
            ReadingRecordKeyMigrationV1(records: swiftDataBook.readingProgress.readingRecords).didMutate
        }
    }

    private static func shouldRunSettingsDateKeyRemediation(in books: [SDUserBook]) -> Bool {
        books.contains { swiftDataBook in
            UserSettingsDateKeyMigrationV1(settings: swiftDataBook.userSettings).didMutate
        }
    }
}

private struct UserSettingsDateKeyMigrationV1 {
    let startDateKey: String
    let targetEndDateKey: String
    let nonReadingDayKeys: [String]
    let didMutate: Bool

    init(settings: UserSettings) {
        let migratedStartDateKey = SettingsDateKeyPolicy.resolveDateKey(
            rawKey: settings.startDateKey,
            legacyDate: settings.startDate
        ).rawValue
        let migratedTargetEndDateKey = SettingsDateKeyPolicy.resolveDateKey(
            rawKey: settings.targetEndDateKey,
            legacyDate: settings.targetEndDate
        ).rawValue
        let migratedNonReadingDayKeys = SettingsDateKeyPolicy.resolveDateKeys(
            rawKeys: settings.nonReadingDayKeys,
            legacyDates: settings.nonReadingDays
        ).map(\.rawValue)

        self.startDateKey = migratedStartDateKey
        self.targetEndDateKey = migratedTargetEndDateKey
        self.nonReadingDayKeys = migratedNonReadingDayKeys
        self.didMutate =
            settings.startDateKey != migratedStartDateKey ||
            settings.targetEndDateKey != migratedTargetEndDateKey ||
            settings.nonReadingDayKeys != migratedNonReadingDayKeys
    }
}

/// 저장된 읽기 기록의 값을 정리한다. 날짜 키는 기록할 때 적힌 그대로 두고 옮기지 않는다(ADR-0010).
private struct ReadingRecordKeyMigrationV1 {
    let migratedRecords: [String: ReadingRecord]
    let didMutate: Bool

    init(records: [String: ReadingRecord]) {
        let migratedRecords = records.mapValues { Self.normalize(record: $0) }

        self.migratedRecords = migratedRecords
        self.didMutate = migratedRecords != records
    }

    private static func normalize(record: ReadingRecord) -> ReadingRecord {
        let pagesRead = max(0, record.pagesRead)
        let targetPages = max(record.targetPages, pagesRead)
        return ReadingRecord(
            targetPages: targetPages,
            pagesRead: pagesRead,
            timeZoneID: ReadingRecord.normalizedTimeZoneID(record.timeZoneID)
        )
    }
}
