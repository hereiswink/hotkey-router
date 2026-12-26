import AppKit
import IOKit
import RouterDiscovery

enum FunctionLayer {
    static let labels: [UInt32:String] = [
        0xff0005:"降低亮度",0xff0004:"提高亮度",0xff010010:"调度中心",
        0x0c0221:"聚焦搜索",0x0c00cf:"听写",0x01009b:"勿扰模式",
        0x0c00b4:"上一首",0x0c00cd:"播放 / 暂停",0x0c00b3:"下一首",
        0x0c00e2:"静音",0x0c00ea:"降低音量",0x0c00e9:"提高音量"
    ]
    static func parse(_ raw: String) -> [Int:String] {
        let values = raw.split(separator: ",").map { UInt32($0.trimmingCharacters(in: .whitespaces).dropFirst(2), radix:16) }
        var result: [Int:String] = [:]
        for i in stride(from: 0, to: values.count - 1, by: 2) {
            guard let usage = values[i], let value = values[i+1], (0x7003a...0x70045).contains(usage) else { continue }
            result[Int(usage - 0x7003a)] = labels[value] ?? "HID \(String(value, radix:16))"
        }
        return result
    }
    static func hardware() -> [Int:String] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDEventService"), &iterator) == 0 else { return [:] }
        defer { IOObjectRelease(iterator) }
        var result: [Int:String] = [:]
        while true {
            let item = IOIteratorNext(iterator)
            if item == 0 { break }
            defer { IOObjectRelease(item) }
            if let raw = IORegistryEntryCreateCFProperty(item,"FnFunctionUsageMap" as CFString,nil,0)?.takeRetainedValue() as? String {
                let rows = parse(raw)
                if rows.count > result.count { result = rows }
            }
        }
        return result
    }
    static func mediaDown(subtype: Int, data: Int) -> Bool {
        subtype == 8 && (data >> 8) & 255 == 10
    }

    static func event(_ type: CGEventType, _ event: CGEvent, layout: Layout) -> String? {
        if type == .keyDown, event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
            let code = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
            if Keys.functionCodes.contains(code), let key = layout.shortcut(code, flags: event.flags) {
                return "标准键  " + layout.display(key)
            }
        }
        guard type.rawValue == 14, let e = NSEvent(cgEvent: event), mediaDown(subtype: Int(e.subtype.rawValue), data: e.data1) else { return nil }
        let names = [0:"提高音量",1:"降低音量",2:"提高亮度",3:"降低亮度",7:"静音",16:"播放 / 暂停",17:"下一首",18:"上一首",19:"快进",20:"快退"]
        return names[e.data1 >> 16].map { "媒体键  " + $0 }
    }
}
