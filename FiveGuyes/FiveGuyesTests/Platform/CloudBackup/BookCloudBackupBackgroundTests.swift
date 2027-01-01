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
        // 시간이 다 된 직후에는 뒤에서 고쳐도 다시 요청하지 않는다.
        #expect(device.backgroundTime.beginCount == 1)
        device.backup.uploadBeforeSuspension()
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

    @Test("전에 시간이 다 된 적이 있어도, 앱이 뒤로 간 직후 끝난 저장을 올린다")
    func editAfterNextDeparture_isUploaded() async throws {
        let device = try await makeSyncedDevice()
        try await device.editReview(book.id, "첫 번째")
        device.backup.uploadBeforeSuspension()
        device.backgroundTime.expire()
        await device.sync()
        device.engine.whileSyncing = { await device.engine.send() }

        device.backgroundTime.isInBackground = true
        device.backup.uploadBeforeSuspension()
        #expect(device.backgroundTime.beginCount == 1)
        try await device.editReview(book.id, "두 번째")
        #expect(device.backgroundTime.beginCount == 2)
        await device.backgroundTime.waitUntilReturned()

        #expect(try server.payload(of: book.id)?.review == "두 번째")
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

    @Test("하던 동기화가 수정을 보내지 못하고 끝나면 앱을 열 때 바로 다시 올린다")
    func refreshJoiningSync_uploadsLeftover() async throws {
        let device = try await makeSyncedDevice()
        let (gate, openGate) = AsyncStream.makeStream(of: Void.self)
        var syncCount = 0
        device.engine.whileSyncing = {
            syncCount += 1
            guard syncCount > 1 else {
                for await _ in gate {}
                return
            }
            await device.engine.send()
        }
        try await device.editReview(book.id, "나가는 순간")
        device.backup.uploadBeforeSuspension()
        while syncCount < 1 { await Task.yield() }
        device.backgroundTime.expire()

        let refresh = Task { await device.backup.refresh() }
        for _ in 0..<20 { await Task.yield() }
        openGate.finish()
        await refresh.value

        #expect(try server.payload(of: book.id)?.review == "나가는 순간")
        #expect(syncCount == 2)
    }

    @Test("뒤에서 하던 동기화가 끝나 갈 때 앱을 열어도 다른 기기의 변경을 받는다")
    func refreshJoiningSync_fetchesNewChanges() async throws {
        let device = try await makeSyncedDevice()
        let other = try BackupTestDevice(server: server)
        await other.sync()
        let (gate, openGate) = AsyncStream.makeStream(of: Void.self)
        var isSyncing = false
        device.engine.whileSyncing = {
            isSyncing = true
            for await _ in gate {}
            await device.engine.send()
        }
        let added = CloudBackupFixture.book(title: "다른 기기의 책")
        try await device.editReview(book.id, "나가는 순간")
        device.backgroundTime.isInBackground = true
        device.backup.uploadBeforeSuspension()
        while !isSyncing { await Task.yield() }
        try await other.repo.addBook(added)
        await other.sync()

        device.backgroundTime.isInBackground = false
        let refresh = Task { await device.backup.refresh() }
        for _ in 0..<20 { await Task.yield() }
        openGate.finish()
        await refresh.value

        #expect(try device.book(added.id) != nil)
    }

    @Test("하던 동기화가 끝나지 않아도 로그아웃을 확인하면 바로 반납한다")
    func signedOutDuringSync_releasesTimeImmediately() async throws {
        let device = try await makeSyncedDevice()
        let (gate, openGate) = AsyncStream.makeStream(of: Void.self)
        var isSyncing = false
        device.engine.whileSyncing = {
            isSyncing = true
            for await _ in gate {}
        }
        let refresh = Task { await device.backup.refresh() }
        while !isSyncing { await Task.yield() }

        device.engine.isAvailable = false
        try await device.editReview(book.id, "나가는 순간")
        device.backup.uploadBeforeSuspension()
        await device.backgroundTime.waitUntilReturned()

        #expect(device.backgroundTime.beginCount == 1)
        openGate.finish()
        await refresh.value
    }

    @Test("계정을 확인하는 동안 또 고쳐도 로그아웃이면 다시 확인하지 않고 반납한다")
    func editWhileChecking_doesNotCheckAgain() async throws {
        let device = try await makeSyncedDevice()
        try await device.editReview(book.id, "나가는 순간")
        device.engine.isAvailable = false
        var checkCount = 0
        device.engine.whileCheckingAccount = {
            checkCount += 1
            device.backup.uploadBeforeSuspension()
        }
        device.backup.uploadBeforeSuspension()
        await device.backgroundTime.waitUntilReturned()
        for _ in 0..<20 { await Task.yield() }

        #expect(checkCount == 1)
        #expect(device.backgroundTime.beginCount == 1)
    }

    @Test("먼저 시작한 계정 확인의 답이 늦게 와도 새 업로드를 멈추지 않는다")
    func staleSignedOutAnswer_isIgnored() async throws {
        let device = try await makeSyncedDevice()
        try await device.editReview(book.id, "나가는 순간")
        device.engine.whileSyncing = { await device.engine.send() }
        device.engine.isAvailable = false
        device.engine.whileCheckingAccount = {
            // 로그아웃으로 답이 정해진 뒤 다시 로그인하고 앱을 나간다.
            device.engine.whileCheckingAccount = nil
            device.engine.isAvailable = true
            await device.backup.refresh()
        }
        await device.backup.refresh()

        #expect(device.backup.status.problem == nil)
        #expect(try server.payload(of: book.id)?.review == "나가는 순간")
    }

    @Test("나중에 시작한 계정 확인이 끝나지 않아도 로그아웃이라는 답을 받으면 바로 반납한다")
    func signedOutAnswer_isUsedWhileAnotherCheckIsPending() async throws {
        let device = try await makeSyncedDevice()
        try await device.editReview(book.id, "나가는 순간")
        let (gate, openGate) = AsyncStream.makeStream(of: Void.self)
        var refresh: Task<Void, Never>?
        device.engine.isAvailable = false
        device.engine.whileCheckingAccount = {
            var isChecking = false
            device.engine.whileCheckingAccount = {
                isChecking = true
                for await _ in gate {}
            }
            refresh = Task { await device.backup.refresh() }
            while !isChecking { await Task.yield() }
        }
        device.backup.uploadBeforeSuspension()
        await device.backgroundTime.waitUntilReturned()

        #expect(!device.backgroundTime.isHeld)
        #expect(device.backup.status.problem == .accountUnavailable)
        openGate.finish()
        await refresh?.value
    }

    @Test("계정을 확인하는 중에 로그아웃하면 늦게 온 답으로 되돌리지 않는다", arguments: [true, false])
    func signedOutWhileChecking_isKept(isInForeground: Bool) async throws {
        let device = try await makeSyncedDevice()
        try await device.editReview(book.id, "나가는 순간")
        device.engine.whileCheckingAccount = { device.engine.emit(.signedOut) }
        if isInForeground {
            await device.backup.refresh()
        } else {
            device.backup.uploadBeforeSuspension()
        }
        await device.backgroundTime.waitUntilReturned()
        for _ in 0..<20 { await Task.yield() }

        #expect(device.backup.status.problem == .accountUnavailable)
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

    @Test("받은 책을 저장하지 못했어도 하던 동기화와 전송이 끝난 뒤에 엔진을 다시 시작한다")
    func restartAfterFailedApply_waitsForSyncAndSending() async throws {
        let device = try await makeSyncedDevice()
        let other = try BackupTestDevice(server: server, books: [CloudBackupFixture.book(title: "다른 기기의 책")])
        await other.sync()

        let engine = FakeBackupEngine(server: server)
        let backup = BookCloudBackup(
            engine: engine,
            repo: UnwritableBackupRepo(base: device.localRepo),
            ledgerStore: device.ledgerStore,
            settingsStore: device.settingsStore,
            backgroundTime: device.backgroundTime
        )
        let (gate, openGate) = AsyncStream.makeStream(of: Void.self)
        var isSyncing = false
        engine.whileSyncing = {
            isSyncing = true
            for await _ in gate {}
        }
        backup.start()
        let refresh = Task { await backup.refresh() }
        while !isSyncing { await Task.yield() }

        let secondRefresh = Task { await backup.refresh() }
        for _ in 0..<20 { await Task.yield() }
        #expect(engine.stopCount == 0)

        openGate.finish()
        await refresh.value
        await secondRefresh.value
        #expect(engine.stopCount == 1)

        // 다시 받은 책도 저장하지 못한 뒤, 자동 엔진이 삭제를 보내고 결과를 기다리는 중
        backup.bookWillBeDeleted(id: book.id)
        let (sendGate, openSendGate) = AsyncStream.makeStream(of: Void.self)
        let sending = Task { try await engine.send(whileSending: { for await _ in sendGate {} }) }
        while server.records[book.id] != nil { await Task.yield() }

        let thirdRefresh = Task { await backup.refresh() }
        for _ in 0..<20 { await Task.yield() }
        #expect(engine.stopCount == 1)

        openSendGate.finish()
        try await sending.value
        await thirdRefresh.value
        #expect(engine.stopCount == 2)
        #expect(!engine.pendingIDs.contains(book.id))
    }

    private func makeSyncedDevice() async throws -> BackupTestDevice {
        let device = try BackupTestDevice(server: server, books: [book])
        await device.sync()
        return device
    }
}

/// 읽기는 되지만 받은 책을 저장하지 못하는 저장소
@MainActor
private struct UnwritableBackupRepo: BookBackupRepo {
    let base: any BookBackupRepo

    func allBooks() throws -> [FGUserBook] { try base.allBooks() }
    func book(id: UUID) throws -> FGUserBook? { try base.book(id: id) }
    func applyBackup(saving books: [FGUserBook], deleting ids: [UUID]) throws -> [FGUserBook] {
        throw CocoaError(.fileWriteNoPermission)
    }
}
