import SwiftUI
import DisplayAlignCore

struct ContentView: View {
    @ObservedObject var model: AppViewModel
    @Environment(\.colorScheme) private var scheme

    private var positionHint: String {
        guard let position = model.current?.macPosition else { return "Connect a display to save a layout." }
        if position == .top { return "Mac above the display. Only Left, Below and Right can be saved." }
        return position.macPositionLabel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Align Displays").font(.title.bold())
                Text(model.memory == nil ? "Connect one external display in extended mode." :
                     "Mac  ·  " + (model.targetDisplay?.name ?? "External Display"))
                    .lineLimit(1).foregroundStyle(.secondary)
            }
            Button(action: model.start) {
                Label("Align", systemImage: "scope")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .foregroundStyle(scheme == .dark ? Color.black : .white)
                    .background(Color.primary, in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.memory == nil)
            .opacity(model.memory == nil ? 0.4 : 1)
            Divider()
            HStack {
                Text("Mac Position").font(.headline)
                Spacer()
                if let current = model.current,
                   let stored = model.memory?.layouts[current.macPosition], stored != current {
                    Button("Update \(current.macPosition.shortLabel) Layout", action: model.save)
                }
            }.frame(height: 22)
            HStack(spacing: 10) {
                ForEach(LayoutMemory.slots) { edge in
                    let saved = model.memory?.layouts[edge]
                    let active = model.current?.macPosition == edge
                    let canSave = active && saved == nil
                    let inUse = saved != nil && model.current == saved
                    Button {
                        if canSave { model.save() } else { model.restore(edge) }
                    } label: {
                        VStack(spacing: 7) {
                            Image(systemName: edge.arrow).font(.title3.weight(.medium))
                            Text(edge.shortLabel).fontWeight(.medium)
                            Text(canSave ? "Click to save" : inUse ? "In use" : saved == nil ? "Not saved" : "Click to apply")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 88)
                        .background(.primary.opacity(active ? 0.10 : 0.04), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.primary.opacity(active ? 0.62 : 0.12)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(saved == nil && !canSave)
                }
            }
            HStack {
                Text(model.errorMessage ?? (model.statusMessage.isEmpty ?
                     positionHint : model.statusMessage))
                    .font(.callout).foregroundStyle(model.errorMessage == nil ? Color.secondary : .primary)
                    .lineLimit(2)
                Spacer()
                Button("Undo", action: model.undo)
                    .disabled(!model.canUndo || model.memory == nil)
                    .keyboardShortcut("z")
            }.frame(height: 32)
        }
        .padding(.horizontal, 24).padding(.top, 10).padding(.bottom, 18)
        .frame(width: 410)
        .background(Color(nsColor: .windowBackgroundColor))
        .disabled(model.edgeCalibration != nil)
    }
}
