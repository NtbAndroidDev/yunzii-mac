import SwiftUI

/// Plays frames in a loop at `fps`; nearest-neighbour scaling so pixels stay crisp.
struct PreviewPlayer: View {
    let frames: [CGImage]
    let fps: Int

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0 / Double(max(1, fps)))) { ctx in
            let i = frames.count <= 1 ? 0
                : Int(ctx.date.timeIntervalSinceReferenceDate * Double(fps)) % frames.count
            Image(decorative: frames[min(i, frames.count - 1)], scale: 1)
                .resizable()
                .interpolation(.none)
        }
    }
}
