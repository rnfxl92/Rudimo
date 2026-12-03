import SwiftUI
import RudimoAudio

struct PixelBandView: View {
    let beat: Double
    let lastHand: Hand?
    let hitAge: TimeInterval
    let take: Int
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The part of the picture, around its middle, that holds the whole band: the bass player reaches
    /// 91 columns left of the middle and the keyboard 94 right of it, and the stage is 78 rows tall.
    nonisolated static let bandSize = (columns: 192, rows: 84)

    /// The side, in points, of one pixel of the picture in a view of this size. Always a whole number
    /// of device pixels, so the picture stays crisp: a view shows more or less of the picture rather
    /// than the same part at an uneven scale.
    nonisolated static func pixel(in size: CGSize, displayScale: CGFloat) -> CGFloat {
        let ideal = max(size.width / 480, min(size.height / 78, size.width / 138))
        return max(1, (ideal * displayScale).rounded()) / displayScale
    }

    var body: some View {
        let art = take == 2 ? BandArt.moonlight : BandArt.sunset
        Canvas(opaque: true) { context, size in
            guard size.width > 0, size.height > 0 else { return }
            let pixel = Self.pixel(in: size, displayScale: displayScale)
            let mid = (size.width / 2 * displayScale).rounded() / displayScale
            let top = ((size.height - 78 * pixel) / 2 * displayScale).rounded() / displayScale
            func frame(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> CGRect {
                CGRect(x: mid + CGFloat(x) * pixel, y: top + CGFloat(y) * pixel,
                       width: CGFloat(width) * pixel, height: CGFloat(height) * pixel)
            }
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.08, green: 0.08, blue: 0.14)))
            context.draw(Image(decorative: art.backdrop, scale: 1).interpolation(.none),
                         in: frame(-240, -8, 480, 96))
            let whole = Int(floor(beat))
            let phase = beat - floor(beat)
            let pulse = !reduceMotion && phase < 0.26
            let lamp = ((whole % 4) + 4) % 4
            if !reduceMotion {
                let x = [-51, -20, 20, 51][lamp]
                context.fill(Path(frame(x - 2, 4, 4, 2)), with: .color(art.lampColor))
            }
            var pose = 0
            if let lastHand, hitAge >= 0, hitAge < 0.11 {
                pose = lastHand == .left ? 1 : 2
            } else if beat < 0 && pulse {
                pose = 3
            }
            let sprite = art.frames[pose * 2 + (pulse ? 1 : 0)]
            context.draw(Image(decorative: sprite, scale: 1).interpolation(.none),
                         in: frame(-41, 6, 82, 68))
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// The city and the eight small performance frames are rasterized once per venue.
private struct BandArt {
    static let sunset = BandArt(night: false)
    static let moonlight = BandArt(night: true)
    let backdrop: CGImage
    let frames: [CGImage]
    let lampColor: Color

    init(night: Bool) {
        let colors = BandInks(night: night)
        var city = PixelSheet(width: 480, height: 96, originY: 8)
        Self.rooftop(in: &city, colors)
        backdrop = city.image
        frames = (0..<8).map { frame in
            var sheet = PixelSheet(width: 82, height: 68)
            let pose = frame / 2
            Self.drummer(in: &sheet, colors, pose: pose, bob: frame % 2)
            Self.kit(in: &sheet, colors)
            if pose == 1 || pose == 2 {
                let x = pose == 1 ? -19 : 22
                sheet.rect(x - 3, 40, 1, 2, colors.cream)
                sheet.rect(x + 2, 39, 1, 2, colors.cream)
            }
            return sheet.image
        }
        lampColor = night ? Color(red: 0.73, green: 1, blue: 0.89) : Color(red: 1, green: 0.87, blue: 0.56)
    }

    private static func rooftop(in p: inout PixelSheet, _ c: BandInks) {
        p.rect(-240, -8, 480, 96, c.sky)
        for (y, color) in [(15, c.haze), (29, c.horizon), (42, c.glow)] {
            p.rect(-240, y, 480, 59 - y, color)
        }
        let moon = c.night ? 38 : -35
        p.disc(moon, 21, 13, c.sun)
        if c.night { p.disc(moon - 5, 17, 11, c.haze) }
        else { for y in [24, 28, 32] { p.rect(moon - 13, y, 26, 1, c.haze) } }
        for i in 0..<35 {
            let x = (i * 83 + 29) % 460 - 230, y = (i * 17 + 9) % 24
            if abs(x - moon) > 16 { p.rect(x, y, i.isMultiple(of: 7) ? 3 : 1, 1, c.star) }
        }
        for layer in 0..<2 {
            var x = -241, index = 0
            while x < 240 {
                let width = 7 + ((index * 7 + layer * 5) % 13)
                let roof = 30 + (index * 13 + layer * 7) % 18 + 5 * layer
                let wall = layer == 0 ? c.distance : c.building
                p.rect(x, roof, width - 1, 60 - roof, wall)
                if index.isMultiple(of: 4) { p.rect(x + 2, roof - 3, 3, 3, wall) }
                for y in stride(from: roof + 3, to: 55, by: 5) {
                    for dx in stride(from: 2, to: width - 2, by: 4) where (dx + y + index) % 3 == 0 {
                        p.rect(x + dx, y, 2, 1, layer == 0 ? c.haze : c.window)
                    }
                }
                x += width
                index += 1
            }
        }
        p.rect(-240, 54, 480, 4, c.ink)
        p.rect(-240, 55, 480, 1, c.edge)
        p.rect(-240, 58, 480, 30, c.floor)
        for x in stride(from: -260, through: 260, by: 23) { p.line(x, 58, x * 2, 88, c.ink) }
        for y in [60, 65, 74, 85] { p.rect(-240, y, 480, 1, c.ink) }
        for x in [-132, -54, 54, 132] { cabinet(in: &p, x: x, c) }
        bandmate(in: &p, x: -84, bass: true, c)
        bandmate(in: &p, x: 83, bass: false, c)
        p.rect(-240, -1, 480, 2, c.ink)
        for x in stride(from: -175, through: 175, by: 35) { p.line(x, -7, x + 11, 0, c.edge) }
        for x in [-121, -86, -51, -20, 20, 51, 86, 121] {
            p.rect(x - 1, 0, 2, 3, c.ink); p.rect(x - 3, 2, 6, 3, c.ink); p.rect(x - 2, 4, 4, 1, c.window)
        }
    }

    private static func cabinet(in p: inout PixelSheet, x: Int, _ c: BandInks) {
        p.rect(x - 8, 39, 17, 25, c.ink); p.rect(x - 7, 40, 15, 22, c.edge)
        p.rect(x - 6, 42, 13, 19, c.building); p.rect(x - 5, 41, 2, 1, c.window)
        for y in [47, 55] {
            p.disc(x, y, 4, c.ink); p.rect(x - 2, y - 2, 4, 1, c.edge); p.rect(x - 1, y, 2, 2, c.edge)
        }
    }

    private static func bandmate(in p: inout PixelSheet, x: Int, bass: Bool, _ c: BandInks) {
        let facing = bass ? 1 : -1
        p.line(x - 2, 49, x - 5, 61, c.ink, 3)
        p.line(x + 1, 48, x + 4, 61, c.ink, 3)
        p.rect(x - 4, 39, 10, 12, c.ink); p.rect(x - 3, 40, 7, 8, c.edge)
        p.rect(x - 4, 31, 8, 8, c.ink); p.rect(x - 3, 34, 6, 4, c.window)
        p.rect(x - 4, 31, 9, 3, c.edge); p.rect(x + 2 * facing, 35, 1, 1, c.ink)
        if bass {
            p.disc(x - 3, 47, 4, c.window); p.rect(x - 5, 47, 3, 1, c.star)
            p.line(x - 3, 47, x + 11, 38, c.window, 2); p.rect(x + 11, 36, 3, 2, c.star)
            p.line(x, 43, x + 5, 43, c.ink, 2); p.rect(x + 6, 41, 3, 2, c.star)
        } else {
            p.line(x - 9, 49, x + 8, 61, c.edge, 2); p.line(x + 7, 49, x - 8, 61, c.edge, 2)
            p.rect(x - 12, 46, 23, 4, c.ink); p.rect(x - 11, 46, 20, 2, c.star)
            for key in stride(from: x - 10, to: x + 8, by: 3) { p.rect(key, 46, 1, 1, c.ink) }
            p.line(x - 2, 41, x - 7, 45, c.window, 2); p.line(x + 4, 40, x + 2, 45, c.window, 2)
        }
    }

    private static func drummer(in p: inout PixelSheet, _ c: BandInks, pose: Int, bob: Int) {
        p.rect(-11, 29, 22, 23, c.ink); p.rect(-10, 30, 20, 20, c.shirt)
        p.rect(-7, 31, 3, 10, c.sleeve); p.rect(5, 32, 2, 13, c.sleeve)
        p.rect(-3, 28, 7, 6, c.skinShadow); p.rect(-2, 33, 5, 2, c.cream)
        let head = [
            "       kkkkkkk", "    kkkhhHHHHhkk", "   khhHHHHHHhhHhk",
            "  kHhHHHhHHHHHhhHk", " khHHHhhHHHHHHHHhHk", " khHhhHHHHhhhhHHHHk",
            " kHHaaaaaaaaaaaaHHhk", "kHHaaaaaaaaaaaaashHk", "kHhHHhHHhhHHhHHhhHk",
            "kkHHssshhssshhssHkk", "kkHsssssssssssssHkk", "eeksskksssskkssskee",
            "eeksskksssskkssskee", "eeksssssSsssssSskee", "eeKssssssSSsssssKee",
            " kkssSsssSSsssSskk", "  kssSssssssssSsk", "   ksssssKKssssK",
            "    kKssssssssK", "      kKKKKKKk"
        ]
        p.sprite(head, x: -10, y: 9 + bob, colors: [
            "k": c.ink, "h": 0x30293d, "H": 0x56465a, "a": c.fabric,
            "s": c.skin, "S": c.cream, "K": c.skinShadow, "e": c.shellLight
        ])
        for side in [-1, 1] {
            let strike = pose == (side < 0 ? 1 : 2), count = pose == 3
            let wristX = side * (count ? 13 : 17), wristY = count ? 20 : (strike ? 39 : 35) + bob
            let tipX = count ? -3 * side : side * (strike ? 20 : 26)
            let tipY = count ? 3 : (strike ? 43 : 20) + bob
            p.line(side * 8, 32 + bob, side * 15, 37 + bob, c.ink, 5)
            p.line(side * 8, 32 + bob, side * 14, 36 + bob, c.shirt, 3)
            p.line(side * 15, 37 + bob, wristX, wristY, c.skinShadow, 3)
            p.line(wristX, wristY, tipX, tipY, c.ink, 2); p.line(wristX, wristY, tipX, tipY, c.cream)
            p.rect(wristX - 1, wristY - 1, 4, 3, c.skin)
        }
    }

    private static func kit(in p: inout PixelSheet, _ c: BandInks) {
        for (x, y, reach) in [(-27, 35, 10), (29, 29, 11)] {
            p.rect(x, y, 2, 61 - y, c.ink); p.rect(x, y + 3, 1, 52 - y, c.metal)
            for side in [-1, 1] { p.line(x, 55, x + 5 * side, 62, c.metal) }
            p.rect(x - reach, y, 2 * reach, 2, c.ink); p.rect(x - reach + 1, y - 1, 2 * reach - 2, 2, c.gold)
            p.rect(x - 4, y - 2, 8, 1, c.cream); p.rect(x, y - 3, 2, 2, c.ink)
            if x < 0 { p.rect(x - reach + 2, y + 3, 2 * reach - 4, 1, c.gold) }
        }
        for (x, y, w, h) in [(-22, 44, 14, 7), (13, 44, 14, 12), (-10, 40, 10, 7), (2, 39, 10, 8)] {
            p.rect(x + 1, y + h, 2, 58 - y - h, c.metal); p.rect(x + w - 3, y + h, 2, 60 - y - h, c.ink)
            p.rect(x, y, w, h, c.ink); p.rect(x + 1, y + 2, w - 2, h - 3, c.shell)
            p.rect(x + 2, y, w - 4, 2, c.cream); p.rect(x + 2, y + 3, 1, h - 4, c.shellLight)
            p.rect(x + w - 4, y + 2, 1, h - 3, c.metal)
        }
        p.disc(1, 54, 11, c.ink); p.disc(0, 53, 11, c.shell); p.disc(0, 53, 9, c.metal)
        p.disc(0, 53, 8, c.ink); p.rect(-2, 47, 4, 2, c.shellLight); p.rect(-4, 49, 4, 3, c.shellLight)
        p.rect(-2, 51, 5, 2, c.cream); p.rect(0, 53, 3, 2, c.cream); p.line(1, 55, -2, 58, c.cream)
        p.line(-7, 59, -11, 65, c.metal, 2); p.line(7, 59, 11, 65, c.metal, 2)
    }
}

private struct BandInks {
    let night: Bool
    let ink: UInt32 = 0x1a192e, skin: UInt32 = 0xe9a477, skinShadow: UInt32 = 0xa46059, cream: UInt32 = 0xffddac
    let gold: UInt32 = 0xdca85d, metal: UInt32 = 0xc3bac2
    var sky: UInt32 { night ? 0x172941 : 0x45324e }
    var haze: UInt32 { night ? 0x243d58 : 0x69415d }
    var horizon: UInt32 { night ? 0x37506b : 0x96576c }
    var glow: UInt32 { night ? 0x46677d : 0xb66e72 }
    var distance: UInt32 { night ? 0x334259 : 0x61445b }
    var building: UInt32 { night ? 0x23354a : 0x433347 }
    var window: UInt32 { night ? 0x5b9390 : 0xb47771 }
    var star: UInt32 { night ? 0x87bab0 : 0xcb9d8b }
    var sun: UInt32 { night ? 0xafdfca : 0xf7ad76 }
    var floor: UInt32 { night ? 0x34394c : 0x4d3545 }
    var edge: UInt32 { night ? 0x455970 : 0x705065 }
    var shirt: UInt32 { night ? 0xffa05b : 0xde7567 }
    var sleeve: UInt32 { night ? 0xb96350 : 0xab525d }
    var fabric: UInt32 { night ? 0xffb479 : 0xffa077 }
    var shell: UInt32 { night ? 0x9667b2 : 0x348e90 }
    var shellLight: UInt32 { night ? 0xdfa1dd : 0x8de1cb }
}

/// Integer coordinates share the frame's horizontal center. Transparent pixels let the kit sit over the city.
private struct PixelSheet {
    let width: Int, height: Int, originY: Int
    private var pixels: [UInt32]

    init(width: Int, height: Int, originY: Int = 0) {
        self.width = width
        self.height = height
        self.originY = originY
        pixels = Array(repeating: 0, count: width * height)
    }

    mutating func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ rgb: UInt32) {
        let left = max(0, x + width / 2), right = min(width, x + width / 2 + w)
        let top = max(0, y + originY), bottom = min(height, y + originY + h)
        guard left < right, top < bottom else { return }
        let rgba = (rgb << 8 | 0xff).bigEndian
        for row in top..<bottom {
            for column in left..<right { pixels[row * width + column] = rgba }
        }
    }

    mutating func line(_ x: Int, _ y: Int, _ endX: Int, _ endY: Int, _ rgb: UInt32, _ weight: Int = 1) {
        let steps = max(1, abs(endX - x), abs(endY - y))
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            rect(x + Int((Double(endX - x) * t).rounded()), y + Int((Double(endY - y) * t).rounded()), weight, weight, rgb)
        }
    }

    mutating func disc(_ x: Int, _ y: Int, _ radius: Int, _ rgb: UInt32) {
        for dy in -radius...radius {
            let dx = Int(sqrt(Double(radius * radius - dy * dy)))
            rect(x - dx, y + dy, dx * 2 + 1, 1, rgb)
        }
    }

    mutating func sprite(_ rows: [String], x: Int, y: Int, colors: [Character: UInt32]) {
        for (row, letters) in rows.enumerated() {
            for (column, code) in letters.enumerated() {
                if let color = colors[code] { rect(x + column, y + row, 1, 1, color) }
            }
        }
    }

    var image: CGImage {
        let data = pixels.withUnsafeBytes { Data($0) } as CFData
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: CGDataProvider(data: data)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }
}
