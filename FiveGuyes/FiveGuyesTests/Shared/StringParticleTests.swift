//
//  StringParticleTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 12/31/26.
//

@testable import FiveGuyes
import Testing

@Suite("조사 선택 테스트")
struct StringParticleTests {
    @Test(
        "받침이 있는 글자로 끝나면 '은'과 '을'을 고른다",
        arguments: ["데미안", "2001", "파친코 1", "토지 3", "Demian"]
    )
    func endsWithFinalConsonant_usesEunAndEul(title: String) {
        #expect(title.subjectParticle() == "은")
        #expect(title.postPositionParticle() == "을")
    }

    @Test(
        "받침이 없는 글자로 끝나면 '는'과 '를'을 고른다",
        arguments: ["아몬드", "코스모스", "1984", "토지 2", "Cosmos", ""]
    )
    func endsWithoutFinalConsonant_usesNeunAndReul(title: String) {
        #expect(title.subjectParticle() == "는")
        #expect(title.postPositionParticle() == "를")
    }
}
