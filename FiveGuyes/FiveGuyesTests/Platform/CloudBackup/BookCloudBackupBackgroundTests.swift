//
//  BookCloudBackupBackgroundTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 1/1/27.
//

@testable import FiveGuyes
import Foundation
import Testing

@Suite("iCloud 백업: 앱이 뒤로 갈 때", .timeLimit(.minutes(1)))
@MainActor
struct BookCloudBackupBackgroundTests {
    enum Obstacle: CaseIterable {
        case backupOff, signedOut, signedOutUnnoticed, offline
    }

    enum Interruption: CaseIterable {
        case backupOff, signedOut, purged
    }

    private let server = FakeBackupServer()
    private let book = CloudBackupFixture.book()

    @Test("올리지 못한 수정이 있으면 시간을 받아 올리고 반납한다", arguments: [true, false])
    func unsentEdit_isUploaded(isEditedInBackground: Bool) async throws {
        let device = try await makeSyncedDevice()
        device.engine.whileSyncing = {
            #expect(device.backgroundTime.isHeld)
            await device.engine.send()
        }

        device.backgroundTime.isInBackground = isEditedInBackground
        try await device.editReview(book.id, "나가는 순간")
        if !isEditedInBackground { device.backup.uploadBeforeSuspension() }
        await device.backgroundTime.waitUntilReturned()

        #expect(try server.payload(of: book.id)?.review == "나가는 순간")
        #expect(device.backgroundTime.beginCount == 1)
        #expect(!device.backgroundTime.isHeld)
    }

    @Test("뒤에서 지운 책도 서버에서 지우고 시간을 반납한다")
    func deletionInBackground_isSent() async throws {
        let device = try await makeSyncedDevice()
        device.engine.whileSyncing = { await device.engine.send() }

        device.backgroundTime.isInBackground = true
        try await device.repo.deleteBook(by: book.id)
        await device.backgroundTime.waitUntilReturned()

        #expect(server.records.isEmpty)
        #expect(!device.backgroundTime.isHeld)
    }

    @Test("올릴 것이 없으면 시간을 요청하지 않는다")
    func nothingToUpload_doesNotRequestTime() async throws {
        let device = try await makeSyncedDevice()

        device.backup.uploadBeforeSuspension()

        #expect(device.backgroundTime.beginCount == 0)
    }

    @Test("앱이 앞에 있을 때 고치면 시간을 요청하지 않는다")
    func editInForeground_doesNotRequestTime() async throws {
        let device = try await makeSyncedDevice()

        try await device.editReview(book.id, "앞에서")

        #expect(device.backgroundTime.beginCount == 0)
    }

    @Test("올릴 수 없으면 시간을 잡고 있지 않는다", arguments: Obstacle.allCases)
    func unavailable_doesNotHoldTime(obstacle: Obstacle) async throws {
        let device = try await makeSyncedDevice()
        switch obstacle {
        case .backupOff:
            device.backup.setEnabled(false)
        case .signedOut:
            device.engine.emit(.signedOut)
        case .signedOutUnnoticed:
            device.engine.isAvailable = false
        case .offline:
            device.engine.fetchError = URLError(.notConnectedToInternet)
        }

        try await device.editReview(book.id, "올리지 못함")
        device.backup.uploadBeforeSuspension()
        await device.backgroundTime.waitUntilReturned()

        // 이미 아는 이유면 요청하지도 않는다.
        let isKnown = obstacle == .backupOff || obstacle == .signedOut
        #expect(device.backgroundTime.beginCount == (isKnown ? 0 : 1))
        #expect(device.entry(book.id)?.needsUpload == true)
    }

    @Test("올리는 동안 다시 고치면 그 내용까지 올린 뒤 반납한다")
    func editDuringUpload_isAlsoUploaded() async throws {
        let device = try await makeSyncedDevice()
        var hasEditedAgain = false
        device.engine.whileSyncing = {
            await device.engine.send()
            guard !hasEditedAgain else { return }
            hasEditedAgain = true
            try await device.editReview(book.id, "두 번째")
        }

        device.backgroundTime.isInBackground = true
        try await device.editReview(book.id, "첫 번째")
        await device.backgroundTime.waitUntilReturned()

        #expect(try server.payload(of: book.id)?.review == "두 번째")
        #expect(device.backgroundTime.beginCount == 1)
        #expect(!device.backgroundTime.isHeld)
    }

    @Test("시간이 다 되면 반납하고, 그 작업은 뒤에 새로 시작한 업로드의 시간을 건드리지 않는다")
    func expiration_releasesOnlyItsOwnTime() async throws {
        let device = try await makeSyncedDevice()
        let (firstGate, openFirst) = AsyncStream.makeStream(of: Void.self)
        let (secondGate, openSecond) = AsyncStream.makeStream(of: Void.self)
        var syncCount = 0
        device.engine.whileSyncing = {
            syncCount += 1
            guard syncCount > 1 else {
                for await _ in firstGate {}
                return
            }
            for await _ in secondGate {}
            await device.engine.send()
        }

        device.backgroundTime.isInBackground = true
        try await device.editReview(book.id, "오래 걸림")
        while syncCount < 1 { await Task.yield() }
        device.backgroundTime.expire()
        #expect(!device.backgroundTime.isHeld)
        #expect(device.entry(book.id)?.needsUpload == true)

        try await device.editReview(book.id, "다시 나감")
        #expect(device.backgroundTime.beginCount == 2)
        openFirst.finish()
        while syncCount < 2 { await Task.yield() }
        for _ in 0..<20 { await Task.yield() }
        #expect(device.backgroundTime.isHeld)

        openSecond.finish()
        await device.backgroundTime.waitUntilReturned()
        #expect(try server.payload(of: book.id)?.review == "다시 나감")
        #expect(syncCount == 2)
    }

    @Test("하던 동기화를 기다리다 시간이 다 되면 새로 동기화하지 않는다")
    func expirationWhileWaiting_doesNotSyncAgain() async throws {
        let device = try await makeSyncedDevice()
        let (gate, openGate) = AsyncStream.makeStream(of: Void.self)
        var syncCount = 0
        device.engine.whileSyncing = {
            syncCount += 1
            for await _ in gate {}
        }
        let refresh = Task { await device.backup.refresh() }
        while syncCount < 1 { await Task.yield() }

        try await device.editReview(book.id, "나가는 순간")
        device.backup.uploadBeforeSuspension()
        for _ in 0..<20 { await Task.yield() }
        device.backgroundTime.expire()
        openGate.finish()
        await refresh.value
        for _ in 0..<20 { await Task.yield() }

        #expect(syncCount == 1)
        #expect(!device.backgroundTime.isHeld)
    }

    @Test("올리는 중에 백업을 끄거나 로그아웃하면 바로 반납한다", arguments: Interruption.allCases)
    func interruption_releasesTimeImmediately(interruption: Interruption) async throws {
        let device = try await makeSyncedDevice()
        let (gate, openGate) = AsyncStream.makeStream(of: Void.self)
        var isSyncing = false
        device.engine.whileSyncing = {
            isSyncing = true
            for await _ in gate {}
        }
        try await device.editReview(book.id, "나가는 순간")
        device.backup.uploadBeforeSuspension()
        while !isSyncing { await Task.yield() }
        #expect(device.backgroundTime.isHeld)

        switch interruption {
        case .backupOff: device.backup.setEnabled(false)
        case .signedOut: device.engine.emit(.signedOut)
        case .purged: device.engine.emit(.zoneDeleted(isPurged: true))
        }

        #expect(!device.backgroundTime.isHeld)
        openGate.finish()
    }

    private func makeSyncedDevice() async throws -> BackupTestDevice {
        let device = try BackupTestDevice(server: server, books: [book])
        await device.sync()
        return device
    }
}
