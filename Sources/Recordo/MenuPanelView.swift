import SwiftUI

/// 메뉴 막대(상단) Recordo 아이콘에서 펼쳐지는 패널.
/// 녹화 제어 + 마우스·커서 설정을 담아, 녹화 중에도 즉시 바꿀 수 있다.
struct MenuPanelView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Recordo").font(.system(size: 18, weight: .bold)).foregroundStyle(Color.appText)
                    Spacer()
                    statusBadge
                }

                if app.isRecording {
                    HStack(spacing: 8) {
                        Circle().fill(app.status == .recording ? Color.appRed : Color.orange)
                            .frame(width: 9, height: 9)
                        Text(app.elapsedString)
                            .font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit()
                            .foregroundStyle(Color.appText)
                    }
                }

                recordingControls

                Divider().padding(.vertical, 2)

                Text("마우스 커서 · 클릭 효과")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.appSub)
                MouseControls()

                if let err = app.lastError {
                    Text(err).font(.system(size: 11)).foregroundStyle(Color.appRed)
                }
            }
            .padding(16)
        }
        .frame(width: 320, height: 560)
        .background(Color.appBg)
    }

    private var statusBadge: some View {
        let (text, color): (String, Color) = {
            switch app.status {
            case .idle: return (app.isPreparing ? "준비 중" : "대기", .appSub)
            case .recording: return ("녹화 중", .appRed)
            case .paused: return ("일시정지", .orange)
            }
        }()
        return HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(color)
        }
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(color.opacity(0.12), in: Capsule())
    }

    @ViewBuilder
    private var recordingControls: some View {
        switch app.status {
        case .idle:
            menuButton(app.isPreparing ? "준비 중…" : "녹화 시작",
                       icon: "record.circle.fill", fg: .white, bg: .appRed) {
                app.startTapped()
            }
            .disabled(app.isPreparing)
        case .recording:
            HStack(spacing: 8) {
                menuButton("일시정지", icon: "pause.fill", fg: .appText, bg: .appCard) { app.pauseTapped() }
                menuButton("정지", icon: "stop.fill", fg: .white, bg: .appRed) { app.stopTapped() }
            }
        case .paused:
            HStack(spacing: 8) {
                menuButton("이어서", icon: "play.fill", fg: .white, bg: .appBlue) { app.resumeTapped() }
                menuButton("정지", icon: "stop.fill", fg: .appText, bg: .appCard) { app.stopTapped() }
            }
        }
    }

    private func menuButton(_ title: String, icon: String, fg: Color, bg: Color,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                Text(title)
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(fg)
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .background(bg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
