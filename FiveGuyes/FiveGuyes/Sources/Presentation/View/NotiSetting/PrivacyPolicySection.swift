//
//  PrivacyPolicySection.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/1/27.
//

import SwiftUI

/// 설정 화면의 개인정보 처리방침 구역. 누르면 브라우저에서 방침을 연다.
struct PrivacyPolicySection: View {
    // App Store Connect에 등록한 방침 URL과 같아야 한다.
    private static let policyURL = URL(string: "https://zaehorang.github.io/read-a-bite/privacy/")

    var body: some View {
        if let policyURL = Self.policyURL {
            VStack(alignment: .leading, spacing: .zero) {
                Rectangle()
                    .frame(height: 1)
                    .foregroundStyle(Color.Separators.gray)
                    .padding(.vertical, 16)

                Link(destination: policyURL) {
                    HStack {
                        Text("개인정보 처리방침")
                            .fontStyle(.title2, weight: .semibold)
                            .foregroundStyle(Color.Labels.primaryBlack1)

                        Spacer()

                        Image(systemName: "chevron.forward")
                            .foregroundStyle(Color.Labels.secondaryBlack2)
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
            }
        }
    }
}
