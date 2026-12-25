import SelcaEngine
import SwiftUI

struct CameraView: View {
    private enum Panel {
        case filters, effects
    }

    @Bindable var model: CameraModel
    @Binding var tab: RootView.Tab

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var panel: Panel?
    @State private var notice: Notice?
    @State private var pinchStart: CGFloat?
    @State private var focusPoint: CGPoint?
    @State private var showsSettings = false
    @State private var holdTask: Task<Void, Never>?
    /// 長押しで録画を始めた後、まだ指を離していない間 true。
    @State private var isHoldingShutter = false

    var body: some View {
        VStack(spacing: 0) {
            if model.permission == .denied {
                permissionNotice
            } else {
                preview
            }
            controls.frame(height: 232).id(Probe.has("rebuild") && model.hasFrame)
        }
        .overlay {
            if model.isScreenLit {
                Color.white.ignoresSafeArea()
            }
        }
        .background { ScreenBrightness(isBoosted: model.isScreenLit) }
        .environment(\.labelTilt, model.labelTilt)
        // 見本の写真は、いまの持ち方と映像で作り直す。
        .onChange(of: model.labelTilt) { model.refreshThumbnails() }
        .onChange(of: tab, initial: true) {
            if tab != .album { model.setMode(tab == .video ? .video : .photo) }
        }
        .onChange(of: panel) { model.refreshThumbnails() }
        .onChange(of: model.presets.list) { model.refreshThumbnails() }
        .task(id: scenePhase) {
            switch scenePhase {
            case .active: await model.start()
            case .background: model.stop()
            default: break
            }
        }
        .onDisappear { model.stop() }
        .alert(item: $model.failure, content: alert)
        .sheet(isPresented: $showsSettings) { CameraSettingsView(model: model) }
    }

    // MARK: - 映像

    private var preview: some View {
        PreviewSurfaceView(surface: model.surface)
            .overlay { touchArea }
            .overlay { noticeText }
            .overlay(alignment: .top) { topBar }
            .overlay(alignment: .bottom) { zoomLabel }
            .overlay(alignment: .bottomLeading) { savedItem }
            .overlay(alignment: .bottomTrailing) { settingsButton }
            .aspectRatio(model.aspect.widthOverHeight, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeOut(duration: 0.2), value: model.aspect)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("camera.preview")
    }

    private var touchArea: some View {
        GeometryReader { geometry in
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { location in
                    model.focus(at: CGPoint(x: location.x / geometry.size.width, y: location.y / geometry.size.height))
                    focusPoint = location
                }
                .gesture(
                    MagnifyGesture()
                        .onChanged { pinch in
                            let start = pinchStart ?? model.zoom
                            pinchStart = start
                            Task { await model.setZoom(start * pinch.magnification) }
                        }
                        .onEnded { _ in pinchStart = nil }
                )
            if let focusPoint {
                Circle()
                    .strokeBorder(.white, lineWidth: 1.5)
                    .frame(width: 64, height: 64)
                    .position(focusPoint)
                    .allowsHitTesting(false)
                    .task(id: focusPoint) {
                        guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
                        self.focusPoint = nil
                    }
            }
        }
    }

    private var topBar: some View {
        HStack {
            Button { model.flash.toggle() } label: {
                OverlayButtonLabel(systemImage: model.flash ? "bolt.fill" : "bolt.slash", isOn: model.flash)
            }
            .accessibilityLabel(isVideo ? "ライト" : "フラッシュ")
            .accessibilityValue(model.flash ? "オン" : "オフ")
            .hiddenInPlace(isVideo && model.position == .front)
            Spacer()
            Button { model.cycleAspect() } label: {
                OverlayButtonLabel(text: model.aspect.label)
            }
            .accessibilityLabel("比率")
            .accessibilityValue(Text(verbatim: model.aspect.label))
            .accessibilityIdentifier("camera.aspect")
            .hiddenInPlace(model.recording != .idle)
            Spacer()
            soundButton.hiddenInPlace(model.recording != .idle)
            Spacer()
            flipButton { OverlayButtonLabel(systemImage: "arrow.triangle.2.circlepath") }
        }
        .buttonStyle(.plain)
        .overlay { if model.isRecording { timer } }
        .padding(12)
    }

    private var isVideo: Bool { model.mode == .video }

    /// 写真ではシャッター音、動画ではマイクの入り切り。
    @ViewBuilder
    private var soundButton: some View {
        if isVideo {
            Button { model.toggleMicrophone() } label: {
                OverlayButtonLabel(systemImage: model.isMicrophoneOn ? "mic.fill" : "mic.slash", isOn: model.isMicrophoneOn)
            }
            .accessibilityLabel("動画の音声")
            .accessibilityValue(model.isMicrophoneOn ? "オン" : "オフ")
            .accessibilityIdentifier("camera.microphone")
        } else {
            Button { model.silent.toggle() } label: {
                OverlayButtonLabel(systemImage: model.silent ? "speaker.slash.fill" : "speaker.wave.2", isOn: model.silent)
            }
            .accessibilityLabel("静音撮影")
            .accessibilityValue(model.silent ? "オン" : "オフ")
        }
    }

    private var timer: some View {
        HStack(spacing: 6) {
            Circle().fill(Theme.record).frame(width: 8, height: 8)
            Text(verbatim: model.recordedSeconds.asPlaybackTime)
                .font(.system(size: 15, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
        }
        .fixedSize()
        .padding(.horizontal, 12)
        .frame(height: 32)
        .background(.black.opacity(0.4), in: Capsule())
        .turnsWithDevice()
        // 横持ちで縦に立てると上にはみ出すので、その分だけ下げる。
        .offset(y: model.labelTilt.isSideways ? 18 : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("録画中")
        .accessibilityValue(Text(verbatim: "\(model.recordedSeconds)秒"))
        .accessibilityIdentifier("camera.timer")
    }

    @ViewBuilder
    private var noticeText: some View {
        if let notice {
            GeometryReader { geometry in
                let size = geometry.size
                let isSideways = model.labelTilt.isSideways
                VStack(spacing: 3) {
                    Text(verbatim: notice.title).font(.system(size: 24, weight: .bold))
                    Text(verbatim: notice.caption).font(.system(size: 13, weight: .medium))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 16)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.45), radius: 5)
                // 縦持ちでは上のボタンを避ける。横持ちでは映像の長い辺が上に来るので、端に寄せる。
                .padding(.top, isSideways ? 28 : 84)
                .frame(
                    width: isSideways ? size.height : size.width,
                    height: isSideways ? size.width : size.height,
                    alignment: .top
                )
                .turnsWithDevice()
                .position(x: size.width / 2, y: size.height / 2)
            }
            .allowsHitTesting(false)
            .transition(.opacity)
            .task(id: notice.id) {
                guard (try? await Task.sleep(for: .seconds(1.5))) != nil else { return }
                withAnimation(.easeIn(duration: 0.3)) { self.notice = nil }
            }
        }
    }

    private var zoomLabel: some View {
        Button {
            Task { await model.setZoom(1) }
        } label: {
            Text(verbatim: "\(Double(model.zoom).formatted(.number.precision(.fractionLength(0...1))))x")
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .turnsWithDevice()
                .frame(width: 44, height: 44)
                .background(.black.opacity(0.28), in: Circle())
        }
        .buttonStyle(.plain)
        .padding(.bottom, 12)
        .accessibilityLabel("ズーム")
        .accessibilityValue(Text(Double(model.zoom), format: .number.precision(.fractionLength(0...1))))
        .accessibilityHint("タップで1倍に戻します")
    }

    private var settingsButton: some View {
        Button { showsSettings = true } label: {
            OverlayButtonLabel(systemImage: "gearshape.fill")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("画質の設定")
        .accessibilityIdentifier("camera.settings")
        .hiddenInPlace(model.recording != .idle)
        .padding(12)
    }

    @ViewBuilder
    private var savedItem: some View {
        if let saved = model.latestSaved {
            Button { tab = .album } label: {
                savedImage(saved)
                    .frame(
                        width: model.labelTilt.isSideways ? 72 : 54,
                        height: model.labelTilt.isSideways ? 54 : 72
                    )
                    .overlay {
                        if saved.isVideo {
                            Image(systemName: "play.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.5), radius: 4)
                        }
                    }
                    .turnsWithDevice()
                    .frame(width: 54, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.white, lineWidth: 2) }
            }
            .buttonStyle(.plain)
            .padding(12)
            .accessibilityLabel(saved.isVideo ? "保存した動画をアルバムで見る" : "保存した写真をアルバムで見る")
            .accessibilityIdentifier("camera.saved")
            .task(id: saved.id) {
                guard (try? await Task.sleep(for: .seconds(3))) != nil else { return }
                model.clearLatestSaved()
            }
        }
    }

    @ViewBuilder
    private func savedImage(_ saved: CameraModel.SavedItem) -> some View {
        if let image = saved.image {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            Theme.muted
        }
    }

    // MARK: - 下の操作部

    @ViewBuilder
    private var controls: some View {
        switch panel {
        case nil:
            VStack(spacing: 0) {
                PresetBar(look: $model.look, presets: model.presets, thumbnails: model.thumbnails, notify: show)
                    .padding(.top, 10)
                Spacer(minLength: 0).frame(maxHeight: 16)
                HStack {
                    panelButton("フィルター", systemImage: "camera.filters", target: .filters)
                    Spacer()
                    shutter(size: 78)
                    Spacer()
                    panelButton("エフェクト", systemImage: "wand.and.stars", target: .effects)
                }
                .padding(.horizontal, 36)
                Spacer(minLength: 0)
                TabSwitcher(tab: $tab)
                    .hiddenInPlace(model.recording != .idle)
                    .padding(.bottom, 8)
            }
        case .filters:
            openPanel { FilterControls(look: $model.look, thumbnails: model.thumbnails) }
                .onChange(of: model.look.filterID, initial: true) {
                    if let filter = model.look.filter { show(Notice(title: filter.name, caption: filter.caption)) }
                }
                .onDisappear { notice = nil }
        case .effects:
            openPanel { EffectControls(look: $model.look) }
        }
    }

    private func openPanel(@ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 4) {
            content().padding(.top, 10)
            Spacer(minLength: 0)
            HStack {
                Button { panel = nil } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 19, weight: .medium))
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("閉じる")
                .accessibilityIdentifier("panel.close")
                Spacer()
                shutter(size: 60)
                Spacer()
                flipButton {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 19, weight: .medium))
                        .turnsWithDevice()
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 28)
            .padding(.bottom, 6)
        }
    }

    private func panelButton(_ title: LocalizedStringKey, systemImage: String, target: Panel) -> some View {
        Button {
            panel = target
        } label: {
            VStack(spacing: 7) {
                Image(systemName: systemImage).font(.system(size: 23))
                Text(title).font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(Theme.ink)
            .fixedSize()
            .turnsWithDevice()
            .frame(width: 72, height: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(target == .filters ? "panel.filters" : "panel.effects")
    }

    private func shutter(size: CGFloat) -> some View {
        Button {
            // 長押しで録り始めた後に指を離しても、録画は続ける。
            guard !isHoldingShutter else { return }
            Task {
                if !isVideo {
                    await model.shoot()
                } else if model.isRecording {
                    await model.stopRecording()
                } else {
                    await model.startRecording()
                }
            }
        } label: {
            EmptyView()
        }
        .buttonStyle(ShutterButtonStyle(
            size: size, isVideo: isVideo, isRecording: model.isRecording, onPressChange: shutterPressChanged
        ))
        // 録画の準備中は、長押しの途中でもある。無効にすると押している指が途切れるので、そのままにする。
        .disabled(model.isCapturing || model.permission != .granted || model.recording == .saving)
        .probeHaptics {
            $0.sensoryFeedback(.impact(weight: .light), trigger: model.isCapturing) { _, isCapturing in isCapturing }
                .sensoryFeedback(.impact(weight: .medium), trigger: isHoldingShutter) { _, isHolding in isHolding }
        }
        .accessibilityLabel(isVideo ? (model.isRecording ? "録画を停止" : "録画を開始") : "撮影")
        .accessibilityActions {
            if !isVideo { Button("動画を撮る", action: switchToVideoAndRecord) }
        }
        .accessibilityIdentifier("camera.shutter")
    }

    /// 写真のままシャッターを押し続けると、動画に切り替えて録り始める。
    private func shutterPressChanged(_ isPressed: Bool) {
        holdTask?.cancel()
        guard isPressed else {
            // 離したときのボタンの処理が済んでから戻す。
            Task { isHoldingShutter = false }
            return
        }
        isHoldingShutter = false
        guard !isVideo else { return }
        holdTask = Task {
            guard (try? await Task.sleep(for: .milliseconds(500))) != nil else { return }
            isHoldingShutter = true
            switchToVideoAndRecord()
        }
    }

    private func switchToVideoAndRecord() {
        model.setMode(.video)
        tab = .video
        Task { await model.startRecording() }
    }

    private func flipButton(@ViewBuilder label: () -> some View) -> some View {
        Button {
            Task { await model.flip() }
        } label: {
            label()
        }
        .accessibilityLabel("カメラを切り替える")
        .accessibilityIdentifier("camera.flip")
        .hiddenInPlace(model.recording != .idle)
    }

    private func show(_ notice: Notice) {
        withAnimation(.easeOut(duration: 0.15)) { self.notice = notice }
    }

    // MARK: - お知らせ

    private var permissionNotice: some View {
        ContentUnavailableView {
            Label("カメラを使えません", systemImage: "camera")
        } description: {
            Text("設定でカメラへのアクセスを許可すると、撮影できます。")
        } actions: {
            Button("設定を開く", action: openSettings).buttonStyle(.borderedProminent)
        }
        .frame(maxHeight: .infinity)
    }

    private func alert(for failure: CameraModel.Failure) -> Alert {
        switch failure {
        case .camera:
            Alert(title: Text("カメラを起動できませんでした"), message: Text("ほかのアプリがカメラを使っていないか確認してください。"))
        case .capture:
            Alert(title: Text("撮影できませんでした"), message: Text("もう一度お試しください。"))
        case .tooShort:
            Alert(title: Text("録画できませんでした"), message: Text("短すぎて、映像が入る前に止まりました。もう少し長く録ってください。"))
        case .save:
            Alert(title: Text("保存できませんでした"), message: Text("空き容量を確認して、もう一度お試しください。"))
        case .saveDenied:
            Alert(
                title: Text(isVideo ? "動画を保存できません" : "写真を保存できません"),
                message: Text("設定で写真への追加を許可してください。"),
                primaryButton: .default(Text("設定を開く"), action: openSettings),
                secondaryButton: .cancel(Text("閉じる"))
            )
        case .microphoneDenied:
            Alert(
                title: Text("マイクを使えません"),
                message: Text("設定でマイクへのアクセスを許可すると、動画に音声が入ります。"),
                primaryButton: .default(Text("設定を開く"), action: openSettings),
                secondaryButton: .cancel(Text("閉じる"))
            )
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }
}

/// 動画では中が赤になり、録画中は停止を表す四角に変わる。
private struct ShutterButtonStyle: ButtonStyle {
    let size: CGFloat
    let isVideo: Bool
    let isRecording: Bool
    let onPressChange: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        let color = isVideo ? Theme.record : Theme.accent
        let inset = isRecording ? 0.32 : 0.16
        let side = size * (1 - 2 * (inset + (configuration.isPressed ? 0.08 : 0)))
        ZStack {
            Circle().fill(color.opacity(0.22))
            Circle().fill(.white).padding(size * 0.09)
            RoundedRectangle(cornerRadius: isRecording ? size * 0.08 : side / 2)
                .fill(color)
                .frame(width: side, height: side)
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        .animation(.easeInOut(duration: 0.2), value: isRecording)
        .onChange(of: configuration.isPressed) { onPressChange(configuration.isPressed) }
    }
}

/// 自撮りフラッシュの間だけ画面を最大の明るさにし、終わったら元に戻す。
private struct ScreenBrightness: UIViewRepresentable {
    let isBoosted: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIView { UIView() }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.update(isBoosted: isBoosted, screen: view.window?.windowScene?.screen)
    }

    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) {
        coordinator.update(isBoosted: false, screen: nil)
    }

    @MainActor
    final class Coordinator {
        private var screen: UIScreen?
        private var original: CGFloat?

        func update(isBoosted: Bool, screen: UIScreen?) {
            if isBoosted, original == nil, let screen {
                self.screen = screen
                original = screen.brightness
                screen.brightness = 1
            } else if !isBoosted, let original {
                self.screen?.brightness = original
                self.original = nil
            }
        }
    }
}
