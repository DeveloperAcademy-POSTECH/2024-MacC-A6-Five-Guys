//
//  PrivacyPolicySection.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/1/27.
//

import SwiftUI

/// 설정 화면의 개인정보 처리방침 구역. 누르면 브라우저에서 방침을 연다.
struct PrivacyPolicySection: View {
    // 1.7.0부터 App Store Connect에 등록할 방침 URL과 같아야 한다.
    private static let policyURL = URL(string: "https://zaehorang.github.io/read-a-bite/privacy/")

    var body: some View {
        if let policyURL = Self.policyURL {
            VStack(alignment: .leading, spacing: .zero) {
                Rectangle()
                    .frame(height: 1)
                    .foregroundStyle(Color.Separators.gray)
                    .padding(.top, 16)
                    .padding(.bottom, 9) // 링크의 최소 높이 44pt가 더하는 여백만큼 줄여 글자 간격을 16pt로 맞춘다.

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
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
            }
        }
    }
}
