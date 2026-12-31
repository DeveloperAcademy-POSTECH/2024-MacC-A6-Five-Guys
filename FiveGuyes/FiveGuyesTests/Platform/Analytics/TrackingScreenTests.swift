//
//  TrackingScreenTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 12/31/26.
//

@testable import FiveGuyes
import Testing

@Suite("GA 화면 조회 매개변수")
struct TrackingScreenTests {
    @Test("화면 class를 비우지 않고 화면 이름과 함께 보낸다")
    func parameters_includeScreenClass() {
        #expect(Tracking.Screen.bookSearch.parameters == [
            "screen_name": "B1_BookSearch",
            "screen_class": "B1_BookSearch"
        ])
    }
}
