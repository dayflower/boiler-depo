import SwiftUI

struct PanelAction: Identifiable {
    let id: String
    let title: String
    var isEnabled = true
    /// Nil for actions that are not a choice.
    var isChecked: Bool?
    let perform: () -> Void
}

/// A modal panel of actions. Standard menus and alerts cannot be driven by a gamepad.
struct ActionPanel: View {
    let title: String
    var message: String?
    let actions: [PanelAction]
    let selection: Int
    let perform: (PanelAction) -> Void
    let dismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
                .contentShape(Rectangle())
                .onTapGesture(perform: dismiss)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline).lineLimit(2).padding(.horizontal, 10)
                if let message {
                    Text(message)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 10)
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(Array(actions.enumerated()), id: \.element.id) {
                                index, action in
                                row(action, isSelected: index == selection)
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .onChange(of: selection) { _, index in
                        if actions.indices.contains(index) { proxy.scrollTo(actions[index].id) }
                    }
                }
                .fixedSize(horizontal: false, vertical: actions.count <= 6)
            }
            .padding(14)
            .frame(width: 340)
            .frame(maxHeight: 300)
            .fixedSize(horizontal: false, vertical: true)
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
            .shadow(radius: 20)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
    }

    private func row(_ action: PanelAction, isSelected: Bool) -> some View {
        Button {
            perform(action)
        } label: {
            HStack {
                Text(action.title).lineLimit(1).truncationMode(.middle)
                Spacer()
                if action.isChecked == true { Image(systemName: "checkmark") }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .background(isSelected ? Color.accentColor : .clear, in: .rect(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .disabled(!action.isEnabled)
        .accessibilityAddTraits(isSelected || action.isChecked == true ? .isSelected : [])
    }
}
