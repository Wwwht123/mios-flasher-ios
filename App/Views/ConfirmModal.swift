import SwiftUI

struct ConfirmModalDetail: Identifiable {
    let id = UUID()
    let key: String
    let value: String
    var valueColor: Color = Palette.text
}

struct ConfirmModalData: Identifiable {
    let id = UUID()
    let icon: String
    let accentColor: Color
    let title: String
    let message: String?
    let details: [ConfirmModalDetail]
    let warning: String?
    let confirmTitle: String
    let cancelTitle: String
    let onConfirm: () -> Void

    init(
        icon: String,
        accentColor: Color = Palette.red,
        title: String,
        message: String? = nil,
        details: [ConfirmModalDetail] = [],
        warning: String? = nil,
        confirmTitle: String,
        cancelTitle: String = "取消",
        onConfirm: @escaping () -> Void
    ) {
        self.icon = icon
        self.accentColor = accentColor
        self.title = title
        self.message = message
        self.details = details
        self.warning = warning
        self.confirmTitle = confirmTitle
        self.cancelTitle = cancelTitle
        self.onConfirm = onConfirm
    }
}

struct ConfirmModalHost: View {
    @Binding var modal: ConfirmModalData?

    private func dismiss() {
        withAnimation(.easeOut(duration: 0.16)) {
            modal = nil
        }
    }

    var body: some View {
        ZStack {
            if let data = modal {
                Color.black.opacity(0.68)
                    .ignoresSafeArea()
                    .onTapGesture { dismiss() }
                    .transition(.opacity)
                    .zIndex(1)

                modalCard(data)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                    .zIndex(2)
            }
        }
    }

    private func modalCard(_ data: ConfirmModalData) -> some View {
        VStack(spacing: 16) {
                VStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(data.accentColor.opacity(0.14))
                            .frame(width: 48, height: 48)
                        Circle()
                            .stroke(data.accentColor.opacity(0.35), lineWidth: 1)
                            .frame(width: 48, height: 48)
                        Image(systemName: data.icon)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(data.accentColor)
                    }

                    Text(data.title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(Palette.text)
                        .multilineTextAlignment(.center)

                    if let message = data.message {
                        Text(message)
                            .font(.system(size: 12.5))
                            .foregroundColor(Palette.muted)
                            .multilineTextAlignment(.center)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if !data.details.isEmpty {
                    VStack(spacing: 8) {
                        ForEach(Array(data.details.enumerated()), id: \.element.id) { index, item in
                            HStack(alignment: .top, spacing: 10) {
                                Text(item.key)
                                    .font(.system(size: 11.5))
                                    .foregroundColor(Palette.muted)
                                    .frame(width: 66, alignment: .leading)
                                Text(item.value)
                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                    .foregroundColor(item.valueColor)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if index < data.details.count - 1 {
                                Rectangle()
                                    .fill(Color.white.opacity(0.06))
                                    .frame(height: 1)
                            }
                        }
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.black.opacity(0.32))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Palette.stroke.opacity(0.8), lineWidth: 1)
                    )
                }

                if let warning = data.warning {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.system(size: 12))
                            .padding(.top, 1)
                        Text(warning)
                            .font(.system(size: 11.5, weight: .medium))
                            .lineSpacing(2.5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundColor(data.accentColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(data.accentColor.opacity(0.12))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(data.accentColor.opacity(0.32), lineWidth: 1)
                    )
                }

                HStack(spacing: 10) {
                    Button {
                        dismiss()
                    } label: {
                        Text(data.cancelTitle)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Palette.text)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(Color.white.opacity(0.08))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(Palette.stroke, lineWidth: 1)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)

                    Button {
                        let action = data.onConfirm
                        dismiss()
                        action()
                    } label: {
                        Text(data.confirmTitle)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(data.accentColor)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
            .frame(maxWidth: 336)
            .background(
                RoundedRectangle(cornerRadius: 20)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.13, green: 0.14, blue: 0.18), Palette.card],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .stroke(Color.white.opacity(0.10), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.55), radius: 24, x: 0, y: 12)
            .padding(.horizontal, 24)
    }
}
