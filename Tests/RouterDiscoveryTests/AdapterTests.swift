import AppKit
import Testing
import RouterCore
import RouterDiscovery
@testable import RouterMonitor

private let layout = Layout(id: "sample", labels: [0: "A", 18: "1", 83: "1", 49: " "])

@Test func ambiguousLayoutKeyDoesNotGuessKeypad() {
    #expect(layout.lookup("1") == nil)
    #expect(layout.lookup("") == nil)
    #expect(layout.lookup("a") == 0)
}

@Test func nativeModifiersMatchAXMenuData() throws {
    let key = try #require(layout.shortcut(0, flags: [.maskCommand, .maskShift, .maskAlphaShift]))
    #expect(key.modifiers == Keys.menuModifiers(1))
    #expect(layout.display(key) == "⇧ + ⌘ + A")
    let arrow = try #require(layout.shortcut(126, flags: [.maskControl]))
    #expect(layout.display(arrow) == "⌃ + ↑")
    #expect(arrow != layout.shortcut(126, flags: [.maskControl, .maskSecondaryFn]))
}

@Test func systemReaderRejectsDisabledOrUnmappedKeys() throws {
    func entry(_ code: Int, _ on: Bool) -> [String:Any] {
        ["enabled": on, "value": ["parameters": [32,code,262144]]]
    }
    let list = layout.systemBindings(from: ["60":entry(49,true), "61":entry(49,false),
        "62":entry(-1,true), "63":entry(65535,true), "64":["enabled":true], "x":entry(49,true)])
    #expect(list.count == 1)
    let result = try #require(list.first)
    #expect(result.switchesSource)
    #expect(result.shortcut == layout.shortcut(49, flags: .maskControl))
    #expect(layout.display(result.shortcut) == "⌃ + 空格")
}

@Test func diagnosticExpectationsOnlyScoreIndependentResults() throws {
    let args = ["--check-key", "⇧ + ⌘ + A", "--check-menus", "one|First;two|Second|另一个",
                "--check-peer", "other"]
    #expect(DiscoveryCheck(arguments: args) == nil)
    let check = try #require(DiscoveryCheck(arguments: args + ["--diagnostics"]))
    let shortcut = try #require(layout.shortcut(0, flags: [.maskCommand, .maskShift]))
    let row = Command(shortcut, title: "另一个…")
    let numbers = check.evaluate(commands: [row], layout: layout, front: "two")
    #expect(numbers["caseIndex"] == 2)
    #expect(numbers["exactCount"] == 1)
    #expect(check.evaluate(commands: [row], layout: layout, front: "one")["exactCount"] == 0)
    #expect(!check.matches(command: row, layout: layout, front: "two", receiver: nil))
    #expect(check.matches(command: row, layout: layout, front: "two", receiver: "other"))
}

@Test func verifyEveryScreenBeforeAcceptingOneReceiver() {
    let rows = Set([Overlay(number: 101, pid: 2), Overlay(number: 102, pid: 2),
                    Overlay(number: 103, pid: 3)])
    #expect(Overlay.belongsToReceiver(rows) { [2, 3].contains($0.pid) })
    #expect(!Overlay.belongsToReceiver(rows) { $0.pid == 2 })
    #expect(!Overlay.belongsToReceiver([]) { _ in true })
}

@Test func focusedRecheckRejectsEveryAmbiguousOrChangedMenu() throws {
    let key = try #require(layout.shortcut(0, flags: .maskCommand))
    let wanted = Command(key, title: "Search")
    let different = Command(key, title: "Other")
    var scan = MenuResult(commands: [wanted], available: true, generation: 8)
    #expect(scan.rejection(for: wanted, windowID: 8) == nil)
    #expect(scan.rejection(for: wanted, windowID: 9) == .windowRejected)
    scan.commands = [wanted, different]
    #expect(scan.rejection(for: wanted, windowID: 8) == .menuAmbiguous)
    scan.commands = [wanted, wanted]
    #expect(scan.rejection(for: wanted, windowID: 8) == .menuAmbiguous)
    scan.commands = [different]
    #expect(scan.rejection(for: wanted, windowID: 8) == .menuChanged)
    scan.commands = []
    scan.disabled = [wanted]
    #expect(scan.rejection(for: wanted, windowID: 8) == .menuMissing)
    scan.partial = true
    #expect(scan.rejection(for: wanted, windowID: 8) == .menuIncomplete)
    scan.available = false
    #expect(scan.rejection(for: wanted, windowID: 8) == .menuUnavailable)
}

@Test func indexedMenuLookupMatchesLinearLookup() {
    var labels = Dictionary(uniqueKeysWithValues: (0..<128).map { (UInt16($0), "K\($0)") })
    labels[1] = "K0"
    let map = Layout(id: "sample", labels: labels)
    let inputs = (0..<4096).map { "k\($0 % 140)" }
    func lookup(_ find: (String) -> UInt16?) -> ([UInt16?], UInt64) {
        let start = DispatchTime.now().uptimeNanoseconds
        let values = inputs.map(find)
        return (values, DispatchTime.now().uptimeNanoseconds - start)
    }
    let linear = lookup { char in
        let matches = labels.filter { $0.value == char.uppercased() }
        return matches.count == 1 ? matches.first?.key : nil
    }
    let indexed = lookup(map.lookup)
    #expect(linear.0 == indexed.0)
    print("4096 synthetic label lookups (µs) linear \(linear.1 / 1000), indexed \(indexed.1 / 1000)")
}

@Test func routeChecksUseOneSnapshotAndKeepAuxiliaryWindows() throws {
    let view = CGRect(x: 0, y: 0, width: 1200, height: 900)
    func row(_ pid: Int32, _ id: Int, _ bounds: CGRect, layer: Int) -> [String: Any] {
        [kCGWindowOwnerPID as String: pid, kCGWindowNumber as String: id,
         kCGWindowBounds as String: bounds.dictionaryRepresentation, kCGWindowLayer as String: layer]
    }
    let panel = CGRect(x: 0, y: 0, width: 320, height: 60)
    let rows = [row(11, 1, view, layer: 0), row(11, 2, panel, layer: 20),
                row(11, 3, .zero, layer: 0), row(22, 4, view, layer: 20)]
    let sample = try #require(WindowSnapshot.route(11, screens: [view], rows: rows))
    #expect(sample.local == [1, 2])
    #expect(sample.layers == [Overlay(number: 1, pid: 11), Overlay(number: 4, pid: 22)])
    #expect(WindowSnapshot.route(11, screens: [view], rows: nil) == nil)
    #expect(WindowSnapshot.route(11, screens: [], rows: rows) == nil)
}

@Test func keyboardFeedbackUsesFrontVisibleWindowAndLargestDisplayOverlap() throws {
    let primary = CGRect(x: 0, y: 0, width: 1500, height: 980)
    let secondary = CGRect(x: -1800, y: -350, width: 1800, height: 1200)
    let screens = [primary, secondary]
    let front = CGRect(x: -860, y: -100, width: 1000, height: 650)
    func row(_ id: Int, _ bounds: CGRect, layer: Int = 0, alpha: Double = 1) -> [String: Any] {
        [kCGWindowOwnerPID as String: Int32(11), kCGWindowNumber as String: id,
         kCGWindowLayer as String: layer, kCGWindowAlpha as String: alpha,
         kCGWindowBounds as String: bounds.dictionaryRepresentation]
    }
    let rows = [row(1, primary, layer: 20), row(2, primary, alpha: 0), row(3, front), row(4, primary)]
    let sample = try #require(WindowSnapshot.route(11, screens: screens, rows: rows))
    #expect(sample.local == [1, 2, 3, 4])
    #expect(sample.frontWindow == front)
    #expect(WindowSnapshot.displayIndex(for: front, screens: screens) == 1)
    #expect(WindowSnapshot.displayIndex(for: front.offsetBy(dx: 4000, dy: 0), screens: screens) == nil)
    #expect(WindowSnapshot.frontWindow(22, rows: rows) == nil)
}
