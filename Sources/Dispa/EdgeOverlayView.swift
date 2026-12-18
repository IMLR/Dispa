import SwiftUI
import DisplayAlignCore

extension RelativeEdge {
    var arrow: String {
        switch self {
        case .left: return "arrow.left"
        case .right: return "arrow.right"
        case .top: return "arrow.up"
        case .bottom: return "arrow.down"
        }
    }
}

struct EdgeOverlayView: View {
    @ObservedObject var model: AppViewModel
    let reference: Bool

    var body: some View {
        GeometryReader { geometry in
            if let session = model.edgeCalibration {
                let size = geometry.size
                let selection: AlignmentSpec? = {
                    if case .edge(let spec) = session.hit { return spec }
                    return nil
                }()
                let anchor = reference ? session.referenceAnchor : selection?.targetAnchor ?? 0.5
                let tint = Color.white
                ZStack {
                    Color(white: 0.075)
                    Canvas { context, size in
                        let w = size.width, h = size.height
                        let horizontal = selection?.edge.isHorizontalArrangement
                        if !reference {
                            let d = session.band
                            let bands: [(RelativeEdge, CGRect)] = [
                                (.left, CGRect(x: 0, y: d, width: d, height: h - 2 * d)),
                                (.right, CGRect(x: w - d, y: d, width: d, height: h - 2 * d)),
                                (.top, CGRect(x: d, y: 0, width: w - 2 * d, height: d)),
                                (.bottom, CGRect(x: d, y: h - d, width: w - 2 * d, height: d))
                            ]
                            for (edge, rect) in bands {
                                let active = edge == selection?.edge.opposite
                                let path = Path(roundedRect: rect.insetBy(dx: 2, dy: 2), cornerRadius: 12)
                                context.fill(path, with: .color(tint.opacity(active ? 0.20 : 0.055)))
                                context.stroke(path, with: .color(tint.opacity(active ? 0.8 : 0.22)), lineWidth: 1)
                            }
                        }
                        func guide(from start: CGPoint, to end: CGPoint, active: Bool) {
                            var path = Path()
                            path.move(to: start)
                            path.addLine(to: end)
                            if active { context.stroke(path, with: .color(tint.opacity(0.15)), lineWidth: 8) }
                            context.stroke(path, with: .color(tint.opacity(active ? 1 : 0.25)), lineWidth: 2)
                        }
                        if reference || horizontal == true {
                            guide(from: CGPoint(x: 0, y: h * anchor), to: CGPoint(x: w, y: h * anchor),
                                  active: horizontal != false)
                        }
                        if reference || horizontal == false {
                            guide(from: CGPoint(x: w * anchor, y: 0), to: CGPoint(x: w * anchor, y: h),
                                  active: horizontal != true)
                        }
                    }
                    VStack(spacing: 13) {
                        Text(reference ? "\(model.referenceName)  ·  \(Int((anchor * 100).rounded()))%" : model.targetDisplay?.name ?? "External Display")
                            .foregroundStyle(tint).font(.headline)
                        if reference {
                            Text("Line up the guide on the other display with the crosshair.")
                        } else if let selection {
                            Label("\(selection.macPosition.positionLabel(of: model.referenceName)) · Click to confirm", systemImage: selection.macPosition.arrow)
                        } else if session.hit == .corner {
                            Text("Move away from the corner to select an edge.").foregroundStyle(.white)
                        } else {
                            Text("Move the pointer to the edge nearest \(model.referenceDisplay?.isBuiltIn == false ? model.referenceName : "your Mac").")
                        }
                        Text("Arrow keys or scroll to move · Space to center · Esc to cancel")
                            .font(.body).foregroundStyle(.secondary)
                        if let error = model.errorMessage {
                            Text(error).font(.body).foregroundStyle(.white)
                        }
                    }
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: min(460, size.width * 0.52))
                    .position(x: size.width * (anchor < 0.5 ? 0.72 : 0.28),
                              y: size.height * (anchor < 0.5 ? 0.74 : 0.26))
                }
                .environment(\.colorScheme, .dark)
            }
        }
        .ignoresSafeArea()
    }
}
