import SwiftUI

struct ContentView: View {
    @EnvironmentObject var app: AppState
    @State private var showMouseOptions = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header

                if app.isRecording {
                    timerCard
                }

                Group {
                    captureCard
                    saveCard
                    soundCard
                    cameraCard
                    mouseCard
                }
                .disabled(app.isRecording)
                .opacity(app.isRecording ? 0.45 : 1)

                if let error = app.lastError {
                    errorBanner(error)
                }

                if !app.isRecording, app.lastOutputURL != nil {
                    savedCard
                }

                actionArea
            }
            .padding(20)
        }
        .frame(width: 400, height: 700)
        .background(Color.appBg)
    }

    // MARK: 헤더

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Recordo").font(.system(size: 24, weight: .bold)).foregroundStyle(Color.appText)
                Text("간편 화면 녹화").font(.system(size: 13)).foregroundStyle(Color.appSub)
            }
            Spacer()
            statusBadge
        }
    }

    private var statusBadge: some View {
        let (text, color): (String, Color) = {
            switch app.status {
            case .idle: return (app.isPreparing ? "준비 중" : "대기", .appSub)
            case .recording: return ("녹화 중", .appRed)
            case .paused: return ("일시정지", .orange)
            }
        }()
        return HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(color.opacity(0.12), in: Capsule())
    }

    // MARK: 타이머 카드

    private var timerCard: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Circle().fill(app.status == .recording ? Color.appRed : Color.orange)
                    .frame(width: 10, height: 10)
                Text(app.status == .recording ? "녹화하고 있어요" : "일시정지됨")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.appSub)
            }
            Text(app.elapsedString)
                .font(.system(size: 46, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.appText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .background(Color.appCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: 녹화 범위

    private var captureCard: some View {
        Card {
            SectionLabel(text: "녹화 범위")
            PillPicker(items: CaptureMode.allCases,
                       selection: $app.captureMode,
                       label: { $0.title },
                       icon: { $0.icon })
            if app.captureMode == .region {
                Text("‘녹화 시작’을 누르면 영역을 드래그해서 정할 수 있어요.")
                    .font(.system(size: 12)).foregroundStyle(Color.appSub)
            }

            Divider().padding(.vertical, 2)

            HStack {
                Text("화질").font(.system(size: 15, weight: .medium)).foregroundStyle(Color.appText)
                Spacer()
                MiniSegmented(options: [30, 60], selection: $app.frameRate, label: { "\($0)fps" })
            }
        }
    }

    // MARK: 저장 위치

    private var saveCard: some View {
        Card {
            SectionLabel(text: "저장 위치")
            HStack(spacing: 10) {
                Image(systemName: "folder.fill").foregroundStyle(Color.appBlue)
                Text(app.saveFolderDisplay)
                    .font(.system(size: 13)).foregroundStyle(Color.appText)
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
            }
            HStack(spacing: 10) {
                Button { app.chooseSaveFolder() } label: {
                    Text("폴더 변경").frame(maxWidth: .infinity).padding(.vertical, 9)
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.appText)
                        .background(Color.appTrack, in: RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain)
                Button { app.openOutputFolder() } label: {
                    Text("폴더 열기").frame(maxWidth: .infinity).padding(.vertical, 9)
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.appText)
                        .background(Color.appTrack, in: RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain)
            }
        }
    }

    // MARK: 소리

    private var soundCard: some View {
        Card {
            SectionLabel(text: "소리")
            ToggleRow(icon: "mic.fill", title: "내 목소리", subtitle: "마이크", isOn: $app.captureMicrophone)
            Divider()
            ToggleRow(icon: "speaker.wave.2.fill", title: "시스템 소리", subtitle: "맥에서 나는 소리", isOn: $app.captureSystemAudio)
        }
    }

    // MARK: 발표자 카메라

    private var cameraCard: some View {
        Card {
            ToggleRow(icon: "person.crop.circle.fill",
                      title: "발표자 카메라",
                      subtitle: "내 모습을 화면 위에 함께 녹화",
                      isOn: $app.captureCamera)

            if app.captureCamera {
                VStack(alignment: .leading, spacing: 12) {
                    Divider()
                    if !app.cameraDevices.isEmpty {
                        HStack {
                            Text("카메라").font(.system(size: 14)).foregroundStyle(Color.appText)
                            Spacer()
                            Picker("", selection: cameraDeviceBinding) {
                                ForEach(app.cameraDevices) { d in
                                    Text(d.name).tag(d.id as String?)
                                }
                            }
                            .labelsHidden()
                            .frame(maxWidth: 190)
                        }
                    }
                    Text("모양").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.appSub)
                    PillPicker(items: CameraShape.allCases, selection: $app.cameraShape, label: { $0.title })
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("크기").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.appSub)
                            PillPicker(items: CameraSize.allCases, selection: $app.cameraSize, label: { $0.title })
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("위치").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.appSub)
                            PillPicker(items: CameraCorner.allCases, selection: $app.cameraCorner, label: { $0.title })
                        }
                    }
                    Text("화면의 동그란 카메라를 드래그해 위치를 옮길 수 있어요." +
                         (app.captureMode == .region ? " 영역 녹화 시엔 선택 영역 안에 두세요." : ""))
                        .font(.system(size: 12)).foregroundStyle(Color.appSub)
                }
            }
        }
    }

    private var cameraDeviceBinding: Binding<String?> {
        Binding(
            get: { app.cameraDeviceID ?? app.cameraDevices.first?.id },
            set: { app.cameraDeviceID = $0 })
    }

    // MARK: 마우스 효과

    private var mouseCard: some View {
        Card {
            Button {
                showMouseOptions.toggle()
            } label: {
                HStack {
                    SectionLabel(text: "마우스 커서 · 클릭 효과")
                    Spacer()
                    Image(systemName: showMouseOptions ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .bold)).foregroundStyle(Color.appSub)
                }
            }
            .buttonStyle(.plain)

            if showMouseOptions {
                MouseControls()
                Text("녹화 중에는 메뉴 막대(상단)의 Recordo 아이콘에서도 바꿀 수 있어요.")
                    .font(.system(size: 12)).foregroundStyle(Color.appSub)
            } else {
                Text(mouseSummary).font(.system(size: 12)).foregroundStyle(Color.appSub)
            }
        }
    }

    private var mouseSummary: String {
        var parts: [String] = ["커서 \(app.cursorShape.title)"]
        if app.cursorHalo { parts.append("강조") }
        if app.clickHighlight { parts.append("클릭 효과") }
        return parts.joined(separator: " · ")
    }

    // MARK: 액션 버튼

    @ViewBuilder
    private var actionArea: some View {
        switch app.status {
        case .idle:
            Button {
                app.startTapped()
            } label: {
                HStack(spacing: 8) {
                    if app.isPreparing {
                        ProgressView().controlSize(.small).tint(.white)
                        Text("준비 중…")
                    } else {
                        Image(systemName: "record.circle.fill")
                        Text("녹화 시작")
                    }
                }
            }
            .buttonStyle(PrimaryButtonStyle(color: .appRed))
            .disabled(app.isPreparing)

        case .recording:
            HStack(spacing: 10) {
                Button { app.pauseTapped() } label: {
                    HStack(spacing: 6) { Image(systemName: "pause.fill"); Text("일시정지") }
                }
                .buttonStyle(SecondaryButtonStyle())
                Button { app.stopTapped() } label: {
                    HStack(spacing: 6) { Image(systemName: "stop.fill"); Text("정지") }
                }
                .buttonStyle(PrimaryButtonStyle(color: .appRed))
            }

        case .paused:
            HStack(spacing: 10) {
                Button { app.resumeTapped() } label: {
                    HStack(spacing: 6) { Image(systemName: "play.fill"); Text("이어서 녹화") }
                }
                .buttonStyle(PrimaryButtonStyle(color: .appBlue))
                Button { app.stopTapped() } label: {
                    HStack(spacing: 6) { Image(systemName: "stop.fill"); Text("정지") }
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    // MARK: 저장 완료 카드

    private var savedCard: some View {
        Card {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 22)).foregroundStyle(Color.appBlue)
                VStack(alignment: .leading, spacing: 2) {
                    Text("녹화가 저장됐어요").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.appText)
                    Text(app.lastOutputURL?.lastPathComponent ?? "")
                        .font(.system(size: 12)).foregroundStyle(Color.appSub).lineLimit(1).truncationMode(.middle)
                }
            }
            HStack(spacing: 10) {
                Button { app.openLastOutput() } label: {
                    Text("재생").frame(maxWidth: .infinity).padding(.vertical, 10)
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                        .background(Color.appBlue, in: RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain)
                Button { app.revealLastOutput() } label: {
                    Text("Finder에서 보기").frame(maxWidth: .infinity).padding(.vertical, 10)
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.appText)
                        .background(Color.appTrack, in: RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain)
            }
        }
    }

    // MARK: 오류 배너

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.appRed)
            Text(message).font(.system(size: 12)).foregroundStyle(Color.appText)
            Spacer()
        }
        .padding(12)
        .background(Color.appRed.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
    }
}
