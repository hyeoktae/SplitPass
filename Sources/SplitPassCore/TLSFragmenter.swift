import Foundation

/// Splits a TLS ClientHello so the SNI host name is cut across two TLS records
/// (and two TCP sends). Simple SNI filters then never see the whole name.
public enum TLSFragmenter {
    /// Total length (5-byte header + body) of the TLS handshake record at the start of `d`; nil if `d` does not start one.
    public static func handshakeRecordLength(_ d: [UInt8]) -> Int? {
        guard d.count >= 5, d[0] == 0x16, d[1] == 0x03 else { return nil }
        return 5 + (Int(d[3]) << 8 | Int(d[4]))
    }

    /// Byte range of the SNI host name inside a buffer that holds a complete ClientHello record.
    public static func sniRange(_ d: [UInt8]) -> Range<Int>? {
        guard let total = handshakeRecordLength(d), d.count >= total else { return nil }
        var i = 5
        func has(_ n: Int) -> Bool { i + n <= total }
        guard has(4), d[i] == 0x01 else { return nil }   // ClientHello
        i += 4
        guard has(34) else { return nil }                 // version + random
        i += 34
        guard has(1) else { return nil }                  // session id
        i += 1 + Int(d[i])
        guard has(2) else { return nil }                  // cipher suites
        i += 2 + u16(d, i)
        guard has(1) else { return nil }                  // compression methods
        i += 1 + Int(d[i])
        guard has(2) else { return nil }                  // extensions
        let extEnd = min(total, i + 2 + u16(d, i))
        i += 2
        while i + 4 <= extEnd {
            let type = u16(d, i), len = u16(d, i + 2), body = i + 4
            guard body + len <= extEnd else { return nil }
            if type == 0x0000 {                           // server_name
                guard len >= 5, d[body + 2] == 0x00 else { return nil }
                let nameLen = u16(d, body + 3), start = body + 5
                guard nameLen > 0, start + nameLen <= body + len else { return nil }
                return start..<(start + nameLen)
            }
            i = body + len
        }
        return nil
    }

    /// Chunks to write as separate TCP sends. `[d]` when there is no SNI to split.
    public static func fragment(_ d: [UInt8]) -> [[UInt8]] {
        guard let total = handshakeRecordLength(d), let sni = sniRange(d) else { return [d] }
        let body = Array(d[5..<total])
        let cut = (sni.lowerBound - 5) + max(1, sni.count / 2)
        func record(_ part: ArraySlice<UInt8>) -> [UInt8] {
            [0x16, d[1], d[2], UInt8(part.count >> 8), UInt8(part.count & 0xff)] + part
        }
        return [record(body[0..<cut]), record(body[cut...]) + d[total...]]
    }

    static func u16(_ d: [UInt8], _ i: Int) -> Int { Int(d[i]) << 8 | Int(d[i + 1]) }
}
