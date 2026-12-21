import SwiftUI

struct ChristmasSnowView: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            Canvas { ctx, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                guard size.width > 0, size.height > 0 else { return }

                // 18 lightweight snowflakes
                for i in 0..<18 {
                    let speed = 0.055 + Double(i % 5) * 0.014
                    let yProgress = (Double(i) * 0.137 + t * speed).truncatingRemainder(dividingBy: 1.0)
                    let y = yProgress * size.height
                    let baseX = (Double(i) * 0.057 + Double(i % 3) * 0.021).truncatingRemainder(dividingBy: 0.96) + 0.02
                    let drift = sin(yProgress * 6.283 + Double(i)) * 10.0
                    let x = baseX * size.width + drift
                    let r = 1.6 + Double(i % 4) * 0.75
                    let alpha = 0.24 + Double(i % 4) * 0.09
                    let rect = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
                    ctx.fill(Path(ellipseIn: rect), with: .color(Color(red: 0.91, green: 1.0, blue: 0.96).opacity(alpha)))
                }

                // Subtle gliding Santa sleigh across top sky
                let santaProgress = (t / 26.0).truncatingRemainder(dividingBy: 1.0)
                let sx = -100.0 + santaProgress * (size.width + 200.0)
                let sy = 56.0 + sin(santaProgress * 12.566) * 5.0
                let sAlpha: Double = santaProgress < 0.06 ? (santaProgress / 0.06) * 0.34 : (santaProgress > 0.94 ? ((1.0 - santaProgress) / 0.06) * 0.34 : 0.34)

                var runner = Path()
                runner.move(to: CGPoint(x: sx, y: sy + 14))
                runner.addLine(to: CGPoint(x: sx + 26, y: sy + 14))
                runner.addLine(to: CGPoint(x: sx + 30, y: sy + 10))
                ctx.stroke(runner, with: .color(Color(red: 1.0, green: 0.85, blue: 0.54).opacity(sAlpha)), lineWidth: 1.6)

                ctx.fill(Path(CGRect(x: sx + 4, y: sy + 8, width: 18, height: 6)), with: .color(Color(red: 0.90, green: 0.22, blue: 0.27).opacity(sAlpha)))
                ctx.fill(Path(ellipseIn: CGRect(x: sx + 10, y: sy + 3, width: 5, height: 5)), with: .color(Color.white.opacity(sAlpha)))

                var reins = Path()
                reins.move(to: CGPoint(x: sx + 22, y: sy + 10))
                reins.addLine(to: CGPoint(x: sx + 54, y: sy + 8))
                ctx.stroke(reins, with: .color(Color(red: 1.0, green: 0.85, blue: 0.54).opacity(sAlpha * 0.8)), lineWidth: 0.9)

                ctx.fill(Path(ellipseIn: CGRect(x: sx + 34, y: sy + 7, width: 9, height: 4.5)), with: .color(Color(red: 1.0, green: 0.92, blue: 0.80).opacity(sAlpha)))
                ctx.fill(Path(ellipseIn: CGRect(x: sx + 49, y: sy + 6, width: 9, height: 4.5)), with: .color(Color(red: 1.0, green: 0.92, blue: 0.80).opacity(sAlpha)))
                ctx.fill(Path(ellipseIn: CGRect(x: sx + 58.5, y: sy + 7, width: 2.6, height: 2.6)), with: .color(NexBeatColors.rose.opacity(sAlpha * 1.6)))
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
