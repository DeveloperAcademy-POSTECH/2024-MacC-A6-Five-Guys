//
//  Tracking.swift
//  FiveGuyes
//
//  Created by zaehorang on 11/23/24.
//

import FirebaseAnalytics

enum Tracking {
    enum Screen: String {
        case splash = "A0_Splash"                   // 스플래시 화면
        case homeBeforeBookSetting = "A1_Home_BeforeBookSetting" // 책 등록 전 메인 홈
        case homeAfterBookSetting = "A2_Home_AfterBookSetting"   // 책 등록 후 메인 홈

        case bookSearch = "B1_BookSearch"         // 책 검색
        case pageSetting = "B2_PageSetting"          // 페이지 입력
        case dateSelection = "B3_DateSelection"  // 날짜 선택
        case registrationResult = "B4_RegistrationResult" // 최종 결과 화면

        case calendarView = "C1_CalendarView"        // 전체 기록 캘린더
        case dailyProgress = "C2_DailyProgress"     // 오늘 읽은 페이지 기록

        case notificationSettings = "D1_NotificationSettings" // 노티 시간 수정 화면

        /// 화면 class를 비워 두면 Firebase가 창의 SwiftUI 타입 이름으로 채운다.
        /// iOS 27에서는 그 이름이 GA 한도(100자)를 넘어 화면 이름까지 함께 버려지므로 직접 넘긴다.
        var parameters: [String: String] {
            [
                AnalyticsParameterScreenName: rawValue,
                AnalyticsParameterScreenClass: rawValue
            ]
        }

        func setTracking() {
            Analytics.logEvent(AnalyticsEventScreenView, parameters: parameters)
        }
    }
}
