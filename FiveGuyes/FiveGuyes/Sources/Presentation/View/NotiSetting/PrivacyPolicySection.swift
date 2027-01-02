//
//  PrivacyPolicySection.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/1/27.
//

import SwiftUI

/// 설정 화면 맨 아래의 작은 개인정보 처리방침 링크. 누르면 브라우저에서 방침을 연다.
struct PrivacyPolicySection: View {
    // 1.7.0부터 App Store Connect에 등록할 방침 URL과 같아야 한다.
    private static let policyURL = URL(string: "https://zaehorang.github.io/read-a-bite/privacy/")

    var body: some View {
        if let policyURL = Self.policyURL {
            Link(destination: policyURL) {
                Text("개인정보 처리방침")
                    .fontStyle(.caption1)
                    .foregroundStyle(Color.Labels.secondaryBlack2)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .frame(maxWidth: .infinity)
        }
    }
}
