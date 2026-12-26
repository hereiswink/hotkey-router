// Frozen design constants for the native targets.
import SwiftUI

package enum HR {
    package enum FontSize {
        package static let action: CGFloat = 15
        package static let body: CGFloat = 13
        package static let caption: CGFloat = 12
        package static let connector: CGFloat = 11
        package static let history: CGFloat = 18
        package static let navigation: CGFloat = 14
        package static let page: CGFloat = 22
        package static let panel: CGFloat = 17
        package static let section: CGFloat = 16
    }
    package enum Color {
        private static func rgb(_ packed: UInt32) -> SwiftUI.Color {
            func channel(_ bits: Int) -> Double { Double((packed >> bits) & 255) / 255 }
            return SwiftUI.Color(.sRGB, red: channel(16), green: channel(8), blue: channel(0))
        }
        package static let accent: SwiftUI.Color = rgb(0x544FE0)
        package static let canvas: SwiftUI.Color = rgb(0xF6F6F6)
        package static let cautionDark: SwiftUI.Color = rgb(0xFFC27A)
        package static let cautionLight: SwiftUI.Color = rgb(0x924F0C)
        package static let inkDark: SwiftUI.Color = rgb(0xADABFF)
        package static let inkLight: SwiftUI.Color = rgb(0x4942CA)
        package static let onAccent: SwiftUI.Color = rgb(0xFFFFFF)
        package static let paper: SwiftUI.Color = rgb(0xFFFFFF)
        package static let paperDark: SwiftUI.Color = rgb(0x252525)
        package static let readyDark: SwiftUI.Color = rgb(0x75DDC5)
        package static let readyLight: SwiftUI.Color = rgb(0x116C62)
    }
    package enum Space {
        package static let group: CGFloat = 12
        package static let history: CGFloat = 20
        package static let inline: CGFloat = 6
        package static let keyGap: CGFloat = 3
        package static let keyInset: CGFloat = 4
        package static let page: CGFloat = 24
        package static let panel: CGFloat = 19
        package static let row: CGFloat = 10
        package static let section: CGFloat = 16
        package static let small: CGFloat = 8
    }
    package enum Radius {
        package static let banner: CGFloat = 16
        package static let button: CGFloat = 9
        package static let card: CGFloat = 14
        package static let key: CGFloat = 6
        package static let notice: CGFloat = 20
        package static let panel: CGFloat = 20
        package static let segment: CGFloat = 8
        package static let track: CGFloat = 11
    }
    package enum Control {
        package static let button: CGFloat = 34
        package static let choiceHeight: CGFloat = 64
        package static let choiceRow: CGFloat = 80
        package static let choiceWidth: CGFloat = 78
        package static let keyAction: CGFloat = 28
        package static let keyDepth: CGFloat = 2
        package static let keyHeight: CGFloat = 22
        package static let keyWidth: CGFloat = 21
        package static let listRow: CGFloat = 64
        package static let navRow: CGFloat = 42
        package static let search: CGFloat = 36
        package static let segment: CGFloat = 29
    }
    package enum Time {
        package static let checking: Int = 240
        package static let confirmation: Int = 10000
        package static let menuEnter: Int = 180
        package static let menuPress: Int = 120
        package static let reading: Int = 450
        package static let slowReading: Int = 900
    }
    package enum Icon {
        package static let base: CGFloat = 32
        package static let catalog: CGFloat = 38
        package static let choice: CGFloat = 41
        package static let detail: CGFloat = 48
        package static let history: CGFloat = 34
        package static let notice: CGFloat = 43
        package static let rule: CGFloat = 33
        package static let target: CGFloat = 30
    }
    package enum Window {
        package static let chooserHeight: CGFloat = 302
        package static let chooserWidth: CGFloat = 484
        package static let emptyHeight: CGFloat = 292
        package static let historyHeight: CGFloat = 460
        package static let historyWidth: CGFloat = 400
        package static let initialHeight: CGFloat = 715
        package static let initialWidth: CGFloat = 1008
        package static let minHeight: CGFloat = 570
        package static let minWidth: CGFloat = 820
        package static let noticeHeight: CGFloat = 86
        package static let noticeTop: CGFloat = 20
        package static let noticeWidth: CGFloat = 410
        package static let sidebar: CGFloat = 182
    }
    package static func pronounce(_ key: String) -> String {
        switch key {
        case "←": "左箭头"
        case "↑": "上箭头"
        case "→": "右箭头"
        case "↓": "下箭头"
        case "↩": "回车"
        case "⇧": "Shift"
        case "⌃": "Control"
        case "⌘": "Command"
        case "⌥": "Option"
        case "␣": "空格"
        default: key
        }
    }
}
