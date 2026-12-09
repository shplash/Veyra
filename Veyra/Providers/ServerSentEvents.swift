import Foundation

struct SSEEvent: Equatable, Sendable {
    let event: String?
    let data: String
    let id: String?
}

enum SSEParserError: Error, Equatable, Sendable {
    case invalidUTF8
    case lineTooLong
    case eventTooLarge
}

struct SSEParser: Sendable {
    static let maximumLineBytes = 1_048_576
    static let maximumEventBytes = 4_194_304

    struct Finish: Equatable, Sendable {
        let discardedIncompleteData: Bool
    }

    private var lineBuffer: [UInt8] = []
    private var pendingCarriageReturn = false
    private var atStreamStart = true
    private var dataLines: [String] = []
    private var dataBytes = 0
    private var eventName: String?
    private var lastEventID: String?

    init() {}

    mutating func feed(_ data: Data) throws -> [SSEEvent] {
        var events: [SSEEvent] = []
        for byte in data {
            if let event = try consume(byte) {
                events.append(event)
            }
        }
        return events
    }

    mutating func consume(_ byte: UInt8) throws -> SSEEvent? {
        switch byte {
        case 0x0D:
            pendingCarriageReturn = true
            return try completeLine()
        case 0x0A:
            if pendingCarriageReturn {
                pendingCarriageReturn = false
                return nil
            }
            return try completeLine()
        default:
            pendingCarriageReturn = false
            lineBuffer.append(byte)
            if lineBuffer.count > Self.maximumLineBytes {
                throw SSEParserError.lineTooLong
            }
            return nil
        }
    }

    func finish() -> Finish {
        Finish(discardedIncompleteData: !lineBuffer.isEmpty || !dataLines.isEmpty)
    }

    private mutating func completeLine() throws -> SSEEvent? {
        var bytes = lineBuffer
        lineBuffer.removeAll(keepingCapacity: true)
        if atStreamStart {
            atStreamStart = false
            if bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
                bytes.removeFirst(3)
            }
        }
        if bytes.isEmpty {
            return dispatch()
        }
        if bytes[0] == 0x3A {
            return nil
        }

        let nameBytes: ArraySlice<UInt8>
        var valueBytes: ArraySlice<UInt8>
        if let separator = bytes.firstIndex(of: 0x3A) {
            nameBytes = bytes[..<separator]
            valueBytes = bytes[(separator + 1)...]
            if valueBytes.first == 0x20 {
                valueBytes = valueBytes.dropFirst()
            }
        } else {
            nameBytes = bytes[...]
            valueBytes = ArraySlice<UInt8>()
        }

        let name = String(decoding: nameBytes, as: UTF8.self)
        switch name {
        case "data":
            let value = try decode(valueBytes)
            dataBytes += value.utf8.count + 1
            if dataBytes > Self.maximumEventBytes {
                throw SSEParserError.eventTooLarge
            }
            dataLines.append(value)
        case "event":
            eventName = try decode(valueBytes)
        case "id":
            let value = try decode(valueBytes)
            if !value.contains("\0") {
                lastEventID = value
            }
        default:
            break
        }
        return nil
    }

    private func decode(_ bytes: ArraySlice<UInt8>) throws -> String {
        guard let value = String(bytes: bytes, encoding: .utf8) else {
            throw SSEParserError.invalidUTF8
        }
        return value
    }

    private mutating func dispatch() -> SSEEvent? {
        let event: SSEEvent?
        if dataLines.isEmpty {
            event = nil
        } else {
            event = SSEEvent(event: eventName, data: dataLines.joined(separator: "\n"), id: lastEventID)
        }
        dataLines.removeAll()
        dataBytes = 0
        eventName = nil
        return event
    }
}
