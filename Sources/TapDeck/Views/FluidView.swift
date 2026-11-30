import SwiftUI

/// State of the liquid visualisation. Lives outside SwiftUI's diffing and is advanced once per drawn frame.
final class FluidModel {
    struct Blob {
        var x: CGFloat
        var y: CGFloat
        var radius: CGFloat
        var target: CGFloat
        var strength: Double
        var color: Int
        var alive: Bool
    }

    /// A bit of liquid a moving finger leaves behind.
    struct Drop {
        var x: CGFloat
        var y: CGFloat
        var radius: CGFloat
        var color: Int
        var born: Double
    }

    struct Ripple {
        var x: CGFloat
        var y: CGFloat
        var strength: Double
        var color: Int
        var born: Double
    }

    static let dropLife = 0.5
    static let rippleLife = 0.8

    var blobs: [Int: Blob] = [:]
    var drops: [Drop] = []
    var ripples: [Ripple] = []
    private var lastTime: Double = 0

    func step(dots: [TouchDot], layout: PadLayout, size: CGSize, now: Double) {
        let dt = min(0.05, max(0, now - lastTime))
        lastTime = now

        for key in blobs.keys {
            blobs[key]?.alive = false
            blobs[key]?.target = 0
        }

        for dot in dots {
            let x = CGFloat(dot.x) * size.width
            let y = CGFloat(1 - dot.y) * size.height
            let index = layout.index(x: dot.x, y: dot.y)
            let color = layout.pads.indices.contains(index) ? layout.pads[index].colorIndex : 0
            let target = 20 + 72 * CGFloat(dot.strength)

            if var blob = blobs[dot.id] {
                let dx = x - blob.x
                let dy = y - blob.y
                if dx * dx + dy * dy > 36, drops.count < 240 {
                    drops.append(Drop(x: blob.x, y: blob.y, radius: blob.radius * 0.72, color: blob.color, born: now))
                }
                blob.x = x
                blob.y = y
                blob.target = target
                blob.strength = dot.strength
                blob.color = color
                blob.alive = true
                blobs[dot.id] = blob
            } else {
                blobs[dot.id] = Blob(x: x, y: y, radius: 8, target: target, strength: dot.strength, color: color, alive: true)
                ripples.append(Ripple(x: x, y: y, strength: dot.strength, color: color, born: now))
            }
        }

        // Liquid swells quickly under pressure and drains a little slower.
        for key in Array(blobs.keys) {
            guard var blob = blobs[key] else { continue }
            let speed: CGFloat = blob.alive ? 16 : 9
            blob.radius += (blob.target - blob.radius) * min(1, CGFloat(dt) * speed)
            if !blob.alive && blob.radius < 2 {
                blobs.removeValue(forKey: key)
            } else {
                blobs[key] = blob
            }
        }

        drops.removeAll { now - $0.born > FluidModel.dropLife }
        ripples.removeAll { now - $0.born > FluidModel.rippleLife }
    }
}

/// Shows every finger as a pool of liquid that grows with pressure, merges with its neighbours
/// and sends out a ring when it lands.
struct FluidView: View {
    @EnvironmentObject var app: AppState
    @State private var model = FluidModel()

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let now = timeline.date.timeIntervalSinceReferenceDate
                model.step(dots: app.dots, layout: app.visualLayout, size: size, now: now)

                let blobs = Array(model.blobs.values)
                let drops = model.drops
                var colors = Set(blobs.map { $0.color })
                for drop in drops { colors.insert(drop.color) }

                // Rings from each landing finger.
                for ripple in model.ripples {
                    let t = CGFloat((now - ripple.born) / FluidModel.rippleLife)
                    let radius = 16 + (50 + 150 * CGFloat(ripple.strength)) * (1 - (1 - t) * (1 - t))
                    let rect = CGRect(x: ripple.x - radius, y: ripple.y - radius, width: radius * 2, height: radius * 2)
                    context.stroke(Path(ellipseIn: rect),
                                   with: .color(Theme.padColor(ripple.color).opacity(Double(1 - t) * 0.7)),
                                   lineWidth: 2)
                }

                // The liquid: blurred shapes cut off at half opacity flow into each other.
                for color in colors {
                    context.drawLayer { layer in
                        layer.addFilter(.alphaThreshold(min: 0.5, color: Theme.padColor(color).opacity(0.9)))
                        layer.addFilter(.blur(radius: 14))
                        layer.drawLayer { inner in
                            for blob in blobs where blob.color == color {
                                let r = blob.radius
                                inner.fill(Path(ellipseIn: CGRect(x: blob.x - r, y: blob.y - r, width: r * 2, height: r * 2)),
                                           with: .color(.white))
                            }
                            for drop in drops where drop.color == color {
                                let age = CGFloat((now - drop.born) / FluidModel.dropLife)
                                let r = drop.radius * (1 - age)
                                inner.fill(Path(ellipseIn: CGRect(x: drop.x - r, y: drop.y - r, width: r * 2, height: r * 2)),
                                           with: .color(.white))
                            }
                        }
                    }
                }

                // Bright core: the harder the press, the larger and whiter it gets.
                for blob in blobs where blob.alive {
                    let r = max(3, blob.radius * (0.18 + 0.5 * CGFloat(blob.strength)))
                    let rect = CGRect(x: blob.x - r, y: blob.y - r, width: r * 2, height: r * 2)
                    context.fill(Path(ellipseIn: rect), with: .color(Color.white.opacity(0.35 + 0.55 * blob.strength)))
                }
            }
        }
        .allowsHitTesting(false)
    }
}
