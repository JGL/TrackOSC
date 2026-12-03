//
//  VTSSender.swift
//  VTubeCore
//
//  What to send and when. Values arrive as fast as the tracking does; one
//  message goes out about every thirtieth of a second carrying every parameter
//  that is still alive. VTube Studio lets go of a parameter that has not
//  been re-sent for a second, so sending them all each time keeps hold of
//  them, and a parameter whose source has gone quiet is dropped here so
//  the avatar goes back to rest. No clock of its own: the caller says what
//  time it is.
//

import Foundation

public struct VTSSender: Sendable {
    /// Seconds between messages: a little under a thirtieth of a second, so a caller ticking thirty times a second is never just too early.
    public var interval: TimeInterval = 0.03
    /// Seconds a value lives without being set again.
    public var hold: TimeInterval = 0.5

    private struct Entry: Sendable { var value: Double; var weight: Double?; var expires: TimeInterval }
    private var entries: [String: Entry] = [:]
    private var lastSend: TimeInterval?

    public init() {}

    /// Set values. `hold` overrides how long these ones live (a rule that fires once can hold its value a while).
    public mutating func set(_ values: [VTSParameterValue], now: TimeInterval, hold: TimeInterval? = nil) {
        for value in values where value.value.isFinite {
            let clamped = Swift.min(Swift.max(value.value, -VTS.valueLimit), VTS.valueLimit)
            let weight = value.weight.map { Swift.min(Swift.max($0, 0), 1) }
            // A value that was to be held for longer is not cut short by a later, shorter-lived one.
            let expires = Swift.max(now + (hold ?? self.hold), entries[value.id]?.expires ?? 0)
            entries[value.id] = Entry(value: clamped, weight: weight, expires: expires)
        }
    }

    public mutating func forget(_ name: String) { entries[name] = nil }
    public mutating func forgetAll() { entries.removeAll(); lastSend = nil }

    /// The names being held at this moment.
    public func live(now: TimeInterval) -> Set<String> {
        Set(entries.filter { $0.value.expires > now }.keys)
    }

    /// The message to send now, if it is time for one and there is anything to say. Sorted by name, so equal states give equal messages.
    public mutating func due(now: TimeInterval) -> [VTSParameterValue]? {
        if let lastSend, now - lastSend < interval - 1e-9 { return nil }
        entries = entries.filter { $0.value.expires > now }
        guard !entries.isEmpty else { return nil }
        lastSend = now
        return entries.sorted { $0.key < $1.key }.map { VTSParameterValue(id: $0.key, value: $0.value.value, weight: $0.value.weight) }
    }
}
