import SwiftUI
import UIKit

enum BoothSpacing {
    static let page: CGFloat = 22
    static let section: CGFloat = 24
    static let card: CGFloat = 18
    static let controlHeight: CGFloat = 52
    static let minimumTapTarget: CGFloat = 44
}

enum BoothType {
    static func editorial(_ size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle) -> Font {
        .custom("Georgia-Bold", size: size, relativeTo: style)
    }
}

struct BoothPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(
                reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.86),
                value: configuration.isPressed
            )
    }
}

extension Color {
    static let boothCream = adaptive(light: "F5F0E8", dark: "191715")
    static let boothPaper = adaptive(light: "FFFCF7", dark: "272320")
    static let boothRed = adaptive(light: "96383B", dark: "D58B83")
    static let boothRedDeep = adaptive(light: "692629", dark: "F1B9AE")
    static let boothAction = adaptive(light: "96383B", dark: "873F3D")
    static let boothActionText = adaptive(light: "FFFCF7", dark: "FFF9F2")
    static let boothGold = adaptive(light: "B89158", dark: "D9B979")
    static let boothInk = adaptive(light: "201B19", dark: "F7F0E8")
    static let boothBrown = adaptive(light: "65574D", dark: "C7B9AC")
    static let boothOverlay = adaptive(light: "201B19", dark: "272320")
    static let boothOverlayText = Color(hex: "FFF9F2")
    static let boothInkFixed = Color(hex: "201B19")

    private static func adaptive(light: String, dark: String) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    init(hex: String) {
        self.init(uiColor: UIColor(hex: hex))
    }
}

private extension UIColor {
    convenience init(hex: String) {
        let value = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var number: UInt64 = 0
        Scanner(string: value).scanHexInt64(&number)

        let alpha, red, green, blue: UInt64
        switch value.count {
        case 3:
            (alpha, red, green, blue) = (255, (number >> 8) * 17, (number >> 4 & 0xF) * 17, (number & 0xF) * 17)
        case 6:
            (alpha, red, green, blue) = (255, number >> 16, number >> 8 & 0xFF, number & 0xFF)
        case 8:
            (alpha, red, green, blue) = (number >> 24, number >> 16 & 0xFF, number >> 8 & 0xFF, number & 0xFF)
        default:
            (alpha, red, green, blue) = (255, 180, 180, 180)
        }

        self.init(
            red: CGFloat(red) / 255,
            green: CGFloat(green) / 255,
            blue: CGFloat(blue) / 255,
            alpha: CGFloat(alpha) / 255
        )
    }
}
