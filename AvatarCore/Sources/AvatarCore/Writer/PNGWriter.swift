//
//  PNGWriter.swift
//  AvatarCore
//
//  A PNG from raw pixels with nothing but Foundation: the image data is
//  stored without compression, which is fine for the small pictures the
//  example figure carries.
//

import Foundation

public enum PNGWriter {
    /// `pixels` are RGBA, row after row from the top, four bytes each.
    public static func png(width: Int, height: Int, pixels: [UInt8]) -> Data {
        precondition(pixels.count == width * height * 4)
        func bigEndian(_ value: UInt32) -> [UInt8] { [UInt8(value >> 24), UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)] }
        func chunk(_ kind: String, _ body: [UInt8]) -> [UInt8] {
            let tagged = Array(kind.utf8) + body
            return bigEndian(UInt32(body.count)) + tagged + bigEndian(crc32(tagged))
        }
        // Each row starts with its filter type (none).
        var raw: [UInt8] = []
        raw.reserveCapacity((width * 4 + 1) * height)
        for row in 0..<height {
            raw.append(0)
            raw.append(contentsOf: pixels[row * width * 4..<(row + 1) * width * 4])
        }
        // zlib: a header, stored blocks of up to 65,535 bytes, then the Adler-32 of the data.
        var stream: [UInt8] = [0x78, 0x01]
        var offset = 0
        repeat {
            let length = min(65535, raw.count - offset)
            let isLast = offset + length >= raw.count
            stream.append(isLast ? 1 : 0)
            stream.append(UInt8(length & 0xFF)); stream.append(UInt8(length >> 8))
            stream.append(UInt8(~length & 0xFF)); stream.append(UInt8((~length >> 8) & 0xFF))
            stream.append(contentsOf: raw[offset..<offset + length])
            offset += length
        } while offset < raw.count
        var a: UInt32 = 1, b: UInt32 = 0
        for byte in raw { a = (a + UInt32(byte)) % 65521; b = (b + a) % 65521 }
        stream.append(contentsOf: bigEndian((b << 16) | a))

        var out: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        out += chunk("IHDR", bigEndian(UInt32(width)) + bigEndian(UInt32(height)) + [8, 6, 0, 0, 0])
        out += chunk("IDAT", stream)
        out += chunk("IEND", [])
        return Data(out)
    }

    private static let table: [UInt32] = (0..<256).map { n in
        var c = UInt32(n)
        for _ in 0..<8 { c = c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func crc32(_ bytes: [UInt8]) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for byte in bytes { c = table[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }
}
