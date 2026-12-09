import Foundation
import XCTest
@testable import Veyra

final class ServerSentEventsTests: XCTestCase {
    private func parse(_ chunks: [Data]) throws -> (events: [SSEEvent], finish: SSEParser.Finish) {
        var parser = SSEParser()
        var events: [SSEEvent] = []
        for chunk in chunks {
            events += try parser.feed(chunk)
        }
        return (events, parser.finish())
    }

    func testMultipleEventsInOneChunk() throws {
        let result = try parse([Data("data: one\n\ndata: two\n\ndata: three\n\n".utf8)])
        XCTAssertEqual(result.events.map(\.data), ["one", "two", "three"])
        XCTAssertFalse(result.finish.discardedIncompleteData)
    }

    func testEventSplitAtEveryByteBoundary() throws {
        let payload = Data("event: message\nid: 7\ndata: alpha\ndata: beta\n\n".utf8)
        let chunks = payload.map { Data([$0]) }
        let result = try parse(chunks)
        XCTAssertEqual(result.events, [SSEEvent(event: "message", data: "alpha\nbeta", id: "7")])
    }

    func testMultibyteCharacterSplitAcrossChunks() throws {
        let payload = Data("data: caf\u{00E9} \u{1F600} \u{4E2D}\n\n".utf8)
        for split in 1..<payload.count {
            let result = try parse([payload.prefix(split), payload.suffix(from: split)])
            XCTAssertEqual(result.events.map(\.data), ["caf\u{00E9} \u{1F600} \u{4E2D}"], "split at \(split)")
        }
    }

    func testCRLFAndLoneCRLineEndings() throws {
        let crlf = try parse([Data("data: a\r\n\r\ndata: b\r\n\r\n".utf8)])
        XCTAssertEqual(crlf.events.map(\.data), ["a", "b"])
        let cr = try parse([Data("data: a\r\rdata: b\r\r".utf8)])
        XCTAssertEqual(cr.events.map(\.data), ["a", "b"])
        let splitCRLF = try parse([Data("data: a\r".utf8), Data("\n\r".utf8), Data("\n".utf8)])
        XCTAssertEqual(splitCRLF.events.map(\.data), ["a"])
    }

    func testCommentsUnknownFieldsAndSingleLeadingSpace() throws {
        let result = try parse([Data(": keep-alive\nretry: 5\ndata:  two spaces\nfoo: bar\n\n".utf8)])
        XCTAssertEqual(result.events.map(\.data), [" two spaces"])
    }

    func testFieldWithoutColonAndEmptyDataLine() throws {
        let result = try parse([Data("data\n\ndata:\n\n".utf8)])
        XCTAssertEqual(result.events.map(\.data), ["", ""])
    }

    func testByteOrderMarkIsIgnoredOnlyAtStart() throws {
        let result = try parse([Data([0xEF, 0xBB, 0xBF]) + Data("data: x\n\n".utf8)])
        XCTAssertEqual(result.events.map(\.data), ["x"])
    }

    func testIncompleteEventIsNotDispatchedAndIsReported() throws {
        let result = try parse([Data("data: complete\n\ndata: partial".utf8)])
        XCTAssertEqual(result.events.map(\.data), ["complete"])
        XCTAssertTrue(result.finish.discardedIncompleteData)

        let noBlankLine = try parse([Data("data: unterminated\n".utf8)])
        XCTAssertTrue(noBlankLine.events.isEmpty)
        XCTAssertTrue(noBlankLine.finish.discardedIncompleteData)
    }

    func testEventWithoutDataIsNotDispatched() throws {
        let result = try parse([Data("event: ping\n\n".utf8)])
        XCTAssertTrue(result.events.isEmpty)
        XCTAssertFalse(result.finish.discardedIncompleteData)
    }

    func testInvalidUTF8InDataThrows() {
        var parser = SSEParser()
        XCTAssertThrowsError(try parser.feed(Data([0x64, 0x61, 0x74, 0x61, 0x3A, 0x20, 0xFF, 0x0A]))) { error in
            XCTAssertEqual(error as? SSEParserError, .invalidUTF8)
        }
    }

    func testOversizedLineThrows() {
        var parser = SSEParser()
        let line = Data(repeating: 0x61, count: SSEParser.maximumLineBytes + 1)
        XCTAssertThrowsError(try parser.feed(line)) { error in
            XCTAssertEqual(error as? SSEParserError, .lineTooLong)
        }
    }

    func testOversizedEventThrows() {
        var parser = SSEParser()
        let line = Data(("data: " + String(repeating: "a", count: 900_000) + "\n").utf8)
        XCTAssertThrowsError(try {
            for _ in 0..<6 { _ = try parser.feed(line) }
        }()) { error in
            XCTAssertEqual(error as? SSEParserError, .eventTooLarge)
        }
    }

    func testEventFieldsDoNotLeakBetweenEvents() throws {
        let result = try parse([Data("event: first\ndata: a\n\ndata: b\n\n".utf8)])
        XCTAssertEqual(result.events.map(\.event), ["first", nil])
    }

    func testIdContainingNULIsIgnoredAndKeepsThePreviousIdentifier() throws {
        let result = try parse([Data("id: 5\ndata: a\n\nid: 6\u{0}7\ndata: b\n\n".utf8)])
        XCTAssertEqual(result.events.map(\.id), ["5", "5"])
    }

    func testExplicitEventNamesApplyOnlyToTheirOwnEvent() throws {
        let result = try parse([Data("event: first\ndata: a\n\nevent: second\ndata: b\n\ndata: c\n\n".utf8)])
        XCTAssertEqual(result.events.map(\.event), ["first", "second", nil])
    }

    func testCarriageReturnAtChunkEndFollowedByLineFeedIsOneLineBreak() throws {
        let result = try parse([Data("data: x\r".utf8), Data("\ndata: y\r\n\r\n".utf8)])
        XCTAssertEqual(result.events.map(\.data), ["x\ny"])
    }
}
