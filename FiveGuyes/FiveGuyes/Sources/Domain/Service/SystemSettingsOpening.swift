//
//  SystemSettingsOpening.swift
//  FiveGuyes
//
//  Created by zaehorang on 2026-02-16.
//

protocol SystemSettingsOpening: Sendable {
    @MainActor
    func openSettings()
}
