import SwiftUI

/// 마우스 커서 + 클릭 효과 설정을 한 번에 펼쳐 보여주는 공용 컨트롤.
/// 메인 창과 메뉴 막대 패널에서 함께 사용한다. (녹화 중 변경 시 즉시 반영)
struct MouseControls: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            label("커서 모양")
            PillPicker(items: CursorShape.allCases, selection: $app.cursorShape, label: { $0.title })

            if app.cursorShape != .system {
                HStack(spacing: 12) {
                    Text("크기").font(.system(size: 14)).foregroundStyle(Color.appText)
                    Slider(value: $app.cursorSize, in: 0.6...3.0).tint(Color.appBlue)
                    ZStack {
                        Circle().fill(Color.appTrack).frame(width: 34, height: 34)
                        Circle().fill(app.cursorColor.color)
                            .frame(width: max(6, min(30, 9 * app.cursorSize)),
                                   height: max(6, min(30, 9 * app.cursorSize)))
                    }
                }
                label("커서 색상")
                ColorRow(selection: $app.cursorColor)
            }

            Divider()
            ToggleRow(icon: "smallcircle.filled.circle", title: "커서 강조", subtitle: "포인터 주변에 헤일로", isOn: $app.cursorHalo)

            Divider()
            ToggleRow(icon: "hand.tap.fill", title: "클릭 효과", subtitle: "클릭할 때 물결 표시", isOn: $app.clickHighlight)
            if app.clickHighlight {
                label("클릭 색상")
                ColorRow(selection: $app.clickColor)
            }
        }
    }

    private func label(_ t: String) -> some View {
        Text(t).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.appSub)
    }
}
