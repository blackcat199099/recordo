import SwiftUI

// 깔끔한 스타일 색상/컴포넌트

extension Color {
    static let appBlue = Palette.blue.color
    static let appText = Color(.sRGB, red: 0.098, green: 0.122, blue: 0.157, opacity: 1) // #191F28
    static let appSub  = Color(.sRGB, red: 0.545, green: 0.584, blue: 0.631, opacity: 1) // #8B95A1
    static let appCard = Color(.sRGB, red: 0.949, green: 0.957, blue: 0.965, opacity: 1) // #F2F4F6
    static let appTrack = Color(.sRGB, red: 0.886, green: 0.906, blue: 0.925, opacity: 1)
    static let appRed  = Palette.red.color
    static let appBg   = Color(.sRGB, red: 1, green: 1, blue: 1, opacity: 1)
}

// MARK: - 카드

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.appCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.appSub)
    }
}

// MARK: - 세그먼트 선택 (pill)

struct PillPicker<T: Hashable & Identifiable>: View {
    let items: [T]
    @Binding var selection: T
    let label: (T) -> String
    var icon: ((T) -> String)? = nil

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items) { item in
                let isSelected = item == selection
                Button {
                    selection = item
                } label: {
                    HStack(spacing: 6) {
                        if let icon { Image(systemName: icon(item)).font(.system(size: 12, weight: .semibold)) }
                        Text(label(item)).font(.system(size: 14, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .foregroundStyle(isSelected ? Color.appText : Color.appSub)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(isSelected ? Color.appBg : Color.clear)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Color.appTrack, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - 작은 세그먼트 (숫자 등)

struct MiniSegmented<V: Hashable>: View {
    let options: [V]
    @Binding var selection: V
    let label: (V) -> String

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.self) { opt in
                let selected = opt == selection
                Button { selection = opt } label: {
                    Text(label(opt))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(selected ? Color.appText : Color.appSub)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(selected ? Color.appBg : Color.clear))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Color.appTrack, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - 토글 행

struct ToggleRow: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(isOn ? Color.appBlue : Color.appSub)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 15, weight: .medium)).foregroundStyle(Color.appText)
                if let subtitle {
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(Color.appSub)
                }
            }
            Spacer()
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Color.appBlue)
        }
    }
}

// MARK: - 색상 선택

struct ColorRow: View {
    @Binding var selection: Palette
    var body: some View {
        HStack(spacing: 10) {
            ForEach(Palette.allCases) { p in
                Circle()
                    .fill(p.color)
                    .frame(width: 26, height: 26)
                    .overlay(Circle().stroke(Color.black.opacity(0.10), lineWidth: 1))
                    .overlay(Circle().stroke(Color.appBlue, lineWidth: selection == p ? 3 : 0))
                    .onTapGesture { selection = p }
            }
            Spacer()
        }
    }
}

// MARK: - 버튼 스타일

struct PrimaryButtonStyle: ButtonStyle {
    var color: Color = .appBlue
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(color.opacity(configuration.isPressed ? 0.85 : 1),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Color.appText)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(Color.appCard.opacity(configuration.isPressed ? 0.7 : 1),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
