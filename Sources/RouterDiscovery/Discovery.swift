import Foundation
import RouterCore

/// Metadata for a menu command. A received global registration can also be observed without one.
public struct Command: Equatable, Sendable {
    public let shortcut: Shortcut
    public let title: String

    // Only used when AX exposes a key without a readable title.
    public let opaqueID: String?
    public var identifiable: Bool { !title.isEmpty || opaqueID != nil }

    public init(_ shortcut: Shortcut, title: String, opaqueID: String? = nil) {
        self.opaqueID = title.isEmpty && opaqueID?.isEmpty == false ? opaqueID : nil
        self.shortcut = shortcut
        self.title = title
    }
}

public struct SystemBinding: Equatable, Sendable {
    public let id: Int
    public let shortcut: Shortcut

    public init(id: Int, shortcut: Shortcut) {
        self.id = id
        self.shortcut = shortcut
    }

    public var switchesSource: Bool { id == 60 || id == 61 }
}

public enum Keys {
    public static let functionCodes: [UInt16] = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90
    ]
    private static let keypad: Set<UInt16> = [65,67,69,71,75,76,78,81,82,83,84,85,86,87,88,89,91,92]

    public static func make(_ code: UInt16, _ modifiers: Set<Shortcut.Modifier>, _ layout: String) -> Shortcut? {
        guard code < 128, !layout.isEmpty else { return nil }
        let area: Shortcut.Area = functionCodes.contains(code) ? .function : keypad.contains(code) ? .keypad : .main
        guard area == .function || !modifiers.isDisjoint(with: [.command, .control, .option, .fn])
        else { return nil }
        return Shortcut(code: code, area: area, modifiers: modifiers, layoutID: layout)
    }

    public static func menuModifiers(_ value: Int) -> Set<Shortcut.Modifier>? {
        guard (0...15).contains(value) else { return nil }
        var result: Set<Shortcut.Modifier> = []
        if value & 8 == 0 { result.insert(.command) }
        if value & 1 != 0 { result.insert(.shift) }
        if value & 2 != 0 { result.insert(.option) }
        if value & 4 != 0 { result.insert(.control) }
        return result
    }
}

/// The two system-defined edges must match the physical timestamps exactly.
/// Only the platform verifier can link a new overlay to the receiving instance.
public struct ObservationWindow: Sendable {
    public enum Outcome: Equatable, Sendable {
        case waiting, inconclusive, external(Int32), inputSource(Int)
    }

    public let shortcut: Shortcut
    public let front: Int32
    public let started: UInt64
    private let bindings: [SystemBinding]
    private let initialSource: String?
    private var up: UInt64?
    private var downReceipt: (UInt64, Int32)?
    private var upReceipt: (UInt64, Int32)?
    private var invalid = false
    private var changedSource: String?
    private var receiver: Int32?
    private var lastStamp: UInt64
    package static let lifetime: UInt64 = 2_000_000_000

    public init?(shortcut: Shortcut, commands: [Command], system: [SystemBinding],
                 front: Int32, at stamp: UInt64, source: String?) {
        guard commands.lazy.filter({ $0.shortcut == shortcut }).prefix(2).count == 1 else { return nil }
        self.init(observing: shortcut, system: system, front: front, at: stamp, source: source)
    }

    /// Observation without a matching local command must never authorize a route.
    package init?(observing shortcut: Shortcut, system: [SystemBinding],
                  front: Int32, at stamp: UInt64, source: String?) {
        guard stamp > 0, front > 0,
              Keys.make(shortcut.code, shortcut.modifiers, shortcut.layoutID) == shortcut else { return nil }
        self.shortcut = shortcut
        self.front = front
        started = stamp
        lastStamp = stamp
        initialSource = source
        bindings = system.filter { $0.shortcut == shortcut }
    }

    public mutating func release(code: UInt16, at stamp: UInt64) {
        guard code == shortcut.code, up == nil, stamp > started else { invalid = true; return }
        up = stamp
        lastStamp = max(lastStamp, stamp)
    }

    public mutating func receipt(pressed: Bool, at stamp: UInt64, pid: Int32) {
        guard pid > 0, pid != front, stamp >= started else { invalid = true; return }
        if pressed {
            guard downReceipt == nil, stamp == started else { invalid = true; return }
            downReceipt = (stamp, pid)
        } else {
            guard downReceipt != nil, upReceipt == nil, stamp > started else { invalid = true; return }
            upReceipt = (stamp, pid)
        }
        lastStamp = max(lastStamp, stamp)
    }

    /// Call only after verifying a *new* window against the pre-press baseline
    /// and checking its owner's signature and launch instance.
    public mutating func overlay(receiver pid: Int32) {
        if let receiver, receiver != pid { invalid = true }
        receiver = pid
    }

    public mutating func source(_ value: String?) {
        guard let value, let initialSource else { return }
        if let changedSource, value != changedSource { invalid = true }
        if value != initialSource { changedSource = value }
    }

    package var provisionalTarget: Int32? {
        invalid || !bindings.isEmpty ? nil : downReceipt?.1
    }

    /// The recipient of this exact press. This alone cannot establish a conflict.
    package var notificationTarget: Int32? {
        guard !invalid, bindings.isEmpty, changedSource == nil, let up,
              let downReceipt, let upReceipt, upReceipt.0 == up,
              downReceipt.1 == upReceipt.1, up - started <= Self.lifetime else { return nil }
        return downReceipt.1
    }

    // When a second physical key arrives, a pending release or response may
    // still belong to this press. Never reuse its window snapshot for that key.
    package var hasPendingResponse: Bool {
        up == nil || downReceipt != nil || upReceipt != nil || receiver != nil || tracksSource
    }

    public var tracksSource: Bool { bindings.contains(where: { $0.switchesSource }) }

    /// A verified panel or activation must still be visible on the deciding tick.
    /// Never latch a transient window into the persistent overlay evidence.
    package func outcome(after elapsed: UInt64, visibleReceiver: Int32?) -> Outcome {
        guard let visibleReceiver else { return outcome(after: elapsed) }
        guard notificationTarget == visibleReceiver, receiver == nil || receiver == visibleReceiver else {
            return .inconclusive
        }
        var sample = self
        sample.receiver = visibleReceiver
        return sample.outcome(after: elapsed)
    }

    /// Use a monotonic interval for expiry. Keep raw timestamps for exact edge matching.
    public func outcome(after elapsed: UInt64) -> Outcome {
        let (stamp, overflow) = started.addingReportingOverflow(elapsed)
        guard !overflow, elapsed <= Self.lifetime else { return .inconclusive }
        guard stamp >= lastStamp else { return .waiting }
        return outcome(at: stamp)
    }

    public func outcome(at now: UInt64) -> Outcome {
        guard !invalid, now >= lastStamp, now - started <= Self.lifetime else { return .inconclusive }
        guard let up, now - up >= 180_000_000 else { return .waiting }
        if changedSource != nil {
            guard receiver == nil, bindings.count == 1, let item = bindings.first,
                  item.switchesSource, downReceipt == nil, upReceipt == nil else { return .inconclusive }
            return .inputSource(item.id)
        }
        guard let downReceipt, let upReceipt else { return .waiting }
        guard upReceipt.0 == up, downReceipt.1 == upReceipt.1, bindings.isEmpty else { return .inconclusive }
        guard let receiver else { return .waiting }
        return receiver == downReceipt.1 ? .external(receiver) : .inconclusive
    }
}
