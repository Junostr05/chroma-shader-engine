import SwiftUI
import AppKit

/// The player's own interface over the shader: everything but the cover, which the shader draws.
struct PlayerOverlay: View {
    let model: PlayerModel

    var body: some View {
        GeometryReader { geo in
            TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                let layout = model.layout()
                let k = geo.size.width / model.pointsSize.width
                let np = model.nowPlaying
                let track = np?.track
                let position = np?.currentPosition() ?? 0
                let duration = track?.duration ?? 0
                let shown = model.dragging ? model.dragFraction * duration : position
                ZStack(alignment: .topLeading) {
                    // A soft dark veil top and bottom, as real players have, so white controls read on any shader.
                    LinearGradient(colors: [.black.opacity(0.32), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.16))
                        .frame(width: geo.size.width, height: geo.size.height)
                    LinearGradient(colors: [.clear, .black.opacity(0.42)], startPoint: UnitPoint(x: 0.5, y: 0.5), endPoint: .bottom)
                        .frame(width: geo.size.width, height: geo.size.height)
                    place(Element.context, layout, k) {
                        Text("PLAYING FROM YOUR LIBRARY").font(.system(size: 10 * k, weight: .semibold)).tracking(1)
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    place(Element.close, layout, k) { button("chevron.down", k, Element.close) }
                    place(Element.more, layout, k) { button("ellipsis", k, Element.more) }
                    place(Element.title, layout, k, alignment: .leading) {
                        Text(track?.title ?? "Nothing playing").font(.system(size: 22 * k, weight: .bold)).lineLimit(1)
                            .foregroundStyle(.white)
                    }
                    place(Element.artist, layout, k, alignment: .leading) {
                        Text(track?.artist ?? "Start a song in Spotify or Music").font(.system(size: 15 * k)).lineLimit(1)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    place(Element.like, layout, k) {
                        button(model.liked ? "heart.fill" : "heart", k, Element.like, tint: model.liked ? .green : .white)
                    }
                    if let r = layout.rects[Element.progress] {
                        let frac = duration > 0 ? min(shown / duration, 1) : 0
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.3))
                            Capsule().fill(.white).frame(width: r.width * k * frac)
                        }
                        .frame(width: r.width * k, height: r.height * k)
                        .position(x: r.midX * k, y: r.midY * k)
                    }
                    if let r = layout.rects[Element.knob] {
                        Circle().fill(.white).frame(width: r.width * k, height: r.height * k)
                            .scaleEffect(model.dragging ? 1.35 : 1)
                            .position(x: r.midX * k, y: r.midY * k)
                    }
                    place(Element.elapsed, layout, k, alignment: .leading) {
                        Text(clock(shown)).font(.system(size: 11 * k).monospacedDigit()).foregroundStyle(.white.opacity(0.7))
                    }
                    place(Element.remaining, layout, k, alignment: .trailing) {
                        Text(duration > 0 ? "-" + clock(max(duration - shown, 0)) : "").font(.system(size: 11 * k).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    place(Element.shuffle, layout, k) {
                        button("shuffle", k, Element.shuffle, tint: model.shuffleOn ? .green : .white)
                    }
                    place(Element.previous, layout, k) { button("backward.fill", k, Element.previous, size: 26) }
                    place(Element.play, layout, k) {
                        let playing = np?.track == nil ? true : (np?.playing ?? true)
                        ZStack {
                            Circle().fill(.white)
                            Image(systemName: playing ? "pause.fill" : "play.fill")
                                .font(.system(size: 28 * k)).foregroundStyle(.black)
                        }
                        .scaleEffect(1 - 0.1 * CGFloat(model.pressedAmount(Element.play)))
                    }
                    place(Element.next, layout, k) { button("forward.fill", k, Element.next, size: 26) }
                    place(Element.repeatMode, layout, k) {
                        button(model.repeatMode == 1 ? "repeat.1" : "repeat", k, Element.repeatMode,
                               tint: model.repeatMode > 0 ? .green : .white)
                    }
                    place(Element.devices, layout, k) { button("hifispeaker", k, Element.devices, size: 18) }
                    place(Element.lyrics, layout, k) {
                        button("quote.bubble", k, Element.lyrics, size: 18, tint: model.lyricsShown ? .green : .white)
                    }
                    place(Element.queue, layout, k) { button("list.bullet", k, Element.queue, size: 18) }
                    place(Element.share, layout, k) { button("square.and.arrow.up", k, Element.share, size: 18) }
                }
                .shadow(color: .black.opacity(0.5), radius: 4)
            }
        }
        .allowsHitTesting(false)
    }

    private func place<Content: View>(_ id: Int, _ layout: PlayerLayout, _ k: CGFloat, alignment: Alignment = .center,
                                      @ViewBuilder _ content: () -> Content) -> some View {
        Group {
            if let r = layout.rects[id] {
                content()
                    .frame(width: r.width * k, height: r.height * k, alignment: alignment)
                    .position(x: r.midX * k, y: r.midY * k)
            }
        }
    }

    private func button(_ symbol: String, _ k: CGFloat, _ id: Int, size: CGFloat = 20, tint: Color = .white) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size * k, weight: .semibold))
            .foregroundStyle(tint)
            .scaleEffect(1 - 0.15 * CGFloat(model.pressedAmount(id)))
    }

    private func clock(_ seconds: Double) -> String {
        let s = Int(max(seconds, 0))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Sends the mouse to the player as a finger: press, drag and release (hold Option for a second, mirrored one).
struct TouchCatcher: NSViewRepresentable {
    let model: PlayerModel

    func makeNSView(context: Context) -> CatcherView {
        let v = CatcherView()
        v.model = model
        return v
    }

    func updateNSView(_ view: CatcherView, context: Context) { view.model = model }

    @MainActor
    final class CatcherView: NSView {
        var model: PlayerModel?

        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        private func uv(_ e: NSEvent) -> SIMD2<Float> {
            let p = convert(e.locationInWindow, from: nil)
            return SIMD2(Float(p.x / max(bounds.width, 1)), Float(p.y / max(bounds.height, 1)))     // y is up, like the shader's uv
        }

        override func mouseDown(with e: NSEvent) {
            model?.pointerDown(uv(e), mirrored: e.modifierFlags.contains(.option), now: CACurrentMediaTime())
        }
        override func mouseDragged(with e: NSEvent) { model?.pointerDragged(uv(e), now: CACurrentMediaTime()) }
        override func mouseUp(with e: NSEvent) { model?.pointerUp(uv(e), now: CACurrentMediaTime()) }
    }
}
