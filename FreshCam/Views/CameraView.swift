import SwiftUI

public struct CameraView: View {
    @EnvironmentObject private var app: FCAppState
    @EnvironmentObject private var camera: FCCameraEngine
    @EnvironmentObject private var library: FCPhotoLibraryEngine
    @Environment(\.scenePhase) private var scenePhase

    public init() {}

    public var body: some View {
        GeometryReader { geo in
            let scrW = max(geo.size.width, 1)
            let scrH = max(geo.size.height, 1)
            let screenRatio = scrW / scrH
            let targetRatio = app.aspectRatio.targetWidthOverHeight(isLandscape: false, screenPortraitRatio: screenRatio)
            let fitW: CGFloat = (app.aspectRatio == .full) ? scrW : min(scrW, scrH * targetRatio)
            let fitH: CGFloat = (app.aspectRatio == .full) ? scrH : (fitW / targetRatio)

            ZStack {
                Color.black.ignoresSafeArea()

                // Aspect-ratio-accurate hardware preview: matches saved photo pixel-for-pixel!
                ZStack {
                    FCCameraPreviewView(
                        camera: camera,
                        extraDigitalScale: camera.state.digitalCropFactor,
                        onTapFocus: { viewPt, devPt in
                            app.handleTapToFocus(viewPoint: viewPt, devicePoint: devPt)
                        },
                        onPinchZoom: { z in
                            app.handlePinchZoom(z)
                        }
                    )
                    if let pt = app.focusReticlePoint {
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.yellow, lineWidth: 1.5)
                            .frame(width: 68, height: 68)
                            .position(pt)
                            .allowsHitTesting(false)
                    }
                }
                .frame(width: fitW, height: fitH)
                .clipped()
                .onAppear { app.screenPortraitRatio = screenRatio }
                .onChange(of: screenRatio) { _, newVal in app.screenPortraitRatio = newVal }

                VStack(spacing: 0) {
                    topStatusBar
                    Spacer()
                    if let toast = app.toastMessage {
                        toastBanner(toast)
                            .padding(.bottom, 8)
                    }
                    if let prog = app.captureProgress {
                        progressBanner(prog)
                            .padding(.bottom, 8)
                    }
                    contextualControlsBar
                        .padding(.bottom, 10)
                    lensPickerBar
                        .padding(.bottom, 12)
                    modeSelectorBar
                        .padding(.bottom, 16)
                    shutterRow
                        .padding(.bottom, 22)
                }
                .padding(.horizontal, 14)
            }
        }
        .ignoresSafeArea()
        .onAppear { app.onAppear() }
        .onDisappear { app.onDisappear() }
        .onChange(of: scenePhase) { _, newPhase in
            app.handleScenePhase(newPhase)
        }
        .sheet(isPresented: $app.showingGallery) {
            GalleryView()
                .environmentObject(app)
                .environmentObject(library)
        }
        .sheet(isPresented: $app.showingControlsSheet) {
            proSettingsSheet
                .presentationDetents([.medium])
        }
    }

    // MARK: - Top Bar

    private var topStatusBar: some View {
        HStack(spacing: 10) {
            // Flash cycle button
            Button {
                let all = FCFlashMode.allCases
                if let i = all.firstIndex(of: app.flashMode) {
                    app.flashMode = all[(i + 1) % all.count]
                    FCHaptics.tick()
                }
            } label: {
                Image(systemName: app.flashMode == .off ? "bolt.slash.fill" : (app.flashMode == .auto ? "bolt.badge.automatic.fill" : "bolt.fill"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(app.flashMode == .on ? .yellow : .white)
                    .frame(width: 36, height: 36)
                    .background(.ultraThinMaterial, in: Circle())
            }

            // Live RAW / Depth hardware badge
            HStack(spacing: 6) {
                Circle()
                    .fill(camera.state.supportsBayerRAW ? Color.green : (camera.state.supportsDepthDelivery ? Color.yellow : Color.orange))
                    .frame(width: 7, height: 7)
                Text(camera.state.supportsBayerRAW ? "12MP BAYER RAW" : (camera.state.supportsDepthDelivery ? "DEPTH + MATTES" : camera.state.activeCameraLabel.uppercased()))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())

            Spacer()

            // Aspect Ratio Selector (matches preview & saved photo 1:1)
            Button {
                app.cycleAspectRatio()
            } label: {
                Text(app.aspectRatio.rawValue)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .background(.ultraThinMaterial, in: Capsule())
            }

            // Quick Face Smoothing Toggle
            Button {
                app.toggleFaceSmoothing()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles")
                    Text("Skin")
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(app.recipe.faceSmoothingEnabled ? .black : .white)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(app.recipe.faceSmoothingEnabled ? Color.yellow : Color.white.opacity(0.18), in: Capsule())
            }

            // Pro Drawer (Skin/Texture/Bokeh/Styles 3)
            Button {
                app.showingControlsSheet = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(.ultraThinMaterial, in: Circle())
            }
        }
        .padding(.top, 50)
    }

    // MARK: - Contextual Mode Controls

    private var contextualControlsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if app.mode == .photo {
                    ForEach(FCHDRMode.allCases) { m in
                        pillButton(title: m.shortLabel, selected: app.hdrMode == m) {
                            app.hdrMode = m
                            FCHaptics.tick()
                        }
                    }
                    if app.hdrMode != .off {
                        Divider().frame(height: 18).background(.white.opacity(0.3))
                        ForEach(FCFrameCount.allCases) { cnt in
                            pillButton(title: cnt.label, selected: app.frameCount == cnt) {
                                app.frameCount = cnt
                                FCHaptics.tick()
                            }
                        }
                    }
                } else if app.mode == .nightSight {
                    pillButton(
                        title: app.combinePortraitWithNightSight ? "Portrait ON" : "+ Portrait",
                        selected: app.combinePortraitWithNightSight
                    ) {
                        app.togglePortraitWithNightSight()
                    }
                    Divider().frame(height: 18).background(.white.opacity(0.3))
                    ForEach(FCFrameCount.allCases) { cnt in
                        pillButton(title: cnt.label, selected: app.frameCount == cnt) {
                            app.frameCount = cnt
                            FCHaptics.tick()
                        }
                    }
                    if !app.isFrontCamera {
                        Divider().frame(height: 18).background(.white.opacity(0.3))
                        ForEach(FCNightShutterOption.allCases) { sh in
                            pillButton(title: sh.rawValue, selected: app.nightShutter == sh) {
                                app.nightShutter = sh
                                FCHaptics.tick()
                            }
                        }
                    }
                } else if app.mode == .portrait {
                    ForEach(FCBokehStyle.allCases) { style in
                        pillButton(title: style.rawValue, selected: app.recipe.bokehStyle == style) {
                            app.recipe.bokehStyle = style
                            FCHaptics.tick()
                        }
                    }
                    pillButton(title: String(format: "f/%.1f", app.recipe.apertureFStop), selected: true) {
                        app.showingControlsSheet = true
                    }
                } else if app.mode == .rawZero {
                    Text("Zero-Process 12MP Bayer DNG · Editable in FreshCam Gallery")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private func pillButton(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(selected ? .black : .white)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(selected ? Color.yellow : Color.black.opacity(0.55), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(selected ? 0 : 0.22), lineWidth: 1))
        }
    }

    // MARK: - Lens / Zoom Bar (0.5x / 1x / 2x / 4x / 8x on Back; 1x / 2x / 4x / 8x on Front)

    private var lensPickerBar: some View {
        let choices: [FCLensChoice] = app.isFrontCamera
            ? [.wide, .crop2x, .tele4x, .tele8x]
            : FCLensChoice.allCases
        let activeZoom = camera.state.displayZoomFactor
        return HStack(spacing: 10) {
            ForEach(choices) { choice in
                let isSel = abs(activeZoom - choice.displayZoom) < (choice == .ultraWide ? 0.25 : (choice.displayZoom >= 4.0 ? 0.9 : 0.4))
                Button {
                    app.selectLens(choice)
                } label: {
                    Text(isSel ? String(format: "%.1f×", activeZoom).replacingOccurrences(of: ".0×", with: "×") : choice.rawValue)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(isSel ? .yellow : .white)
                        .frame(width: 42, height: 42)
                        .background(isSel ? Color.black.opacity(0.75) : Color.black.opacity(0.42), in: Circle())
                        .overlay(Circle().stroke(isSel ? Color.yellow : Color.white.opacity(0.25), lineWidth: isSel ? 1.5 : 1))
                }
            }
        }
    }

    // MARK: - Mode Strip

    private var modeSelectorBar: some View {
        HStack(spacing: 18) {
            ForEach(FCCameraMode.allCases) { m in
                let sel = app.mode == m
                Button {
                    app.selectMode(m)
                } label: {
                    Text(m.rawValue.uppercased())
                        .font(.system(size: 12, weight: sel ? .heavy : .semibold))
                        .foregroundStyle(sel ? .yellow : .white.opacity(0.72))
                }
            }
        }
    }

    // MARK: - Shutter Row

    private var shutterRow: some View {
        HStack {
            // Gallery thumbnail
            Button {
                app.showingGallery = true
            } label: {
                Group {
                    if let thumb = library.latestThumbnail {
                        Image(uiImage: thumb)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(systemName: "photo.on.rectangle")
                            .font(.system(size: 20))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 52, height: 52)
                .background(Color.white.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.35), lineWidth: 1))
            }

            Spacer()

            // Main Shutter
            Button {
                app.triggerShutter()
            } label: {
                ZStack {
                    Circle()
                        .stroke(Color.white, lineWidth: 4)
                        .frame(width: 78, height: 78)
                    if app.isCapturing {
                        ProgressView()
                            .tint(.yellow)
                    } else {
                        Circle()
                            .fill(app.mode == .nightSight ? Color.yellow : Color.white)
                            .frame(width: 64, height: 64)
                    }
                }
            }
            .disabled(app.isCapturing)

            Spacer()

            // Front / Rear Switch
            Button {
                app.toggleFrontBackCamera()
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(Color.white.opacity(0.16), in: Circle())
            }
            .disabled(app.isCapturing)
        }
    }

    // MARK: - Banners & Pro Sheet

    private func toastBanner(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.black.opacity(0.82), in: Capsule())
    }

    private func progressBanner(_ prog: FCCaptureProgress) -> some View {
        VStack(spacing: 6) {
            Text(prog.stage)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.yellow)
            ProgressView(value: prog.fraction)
                .tint(.yellow)
                .frame(width: 220)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 14))
    }

    private var proSettingsSheet: some View {
        NavigationStack {
            Form {
                Section("Skin Smoothing & Texture (Pore-Preserving)") {
                    Toggle("Face Smoothing", isOn: $app.recipe.faceSmoothingEnabled)
                    sliderRow("Skin Smooth", value: $app.recipe.skinSmoothing, range: 0...1, enablesSkin: true)
                    sliderRow("Micro-Texture (Pores)", value: $app.recipe.microTexture, range: 0...1)
                    sliderRow("Redness Evening", value: $app.recipe.rednessEvening, range: 0...1, enablesSkin: true)
                    sliderRow("Soft Glow", value: $app.recipe.skinGlow, range: 0...1, enablesSkin: true)
                    sliderRow("Film Grain", value: $app.recipe.filmGrain, range: 0...1)
                }

                Section("Aspect Ratio") {
                    Picker("Photo Ratio", selection: $app.aspectRatio) {
                        ForEach(FCAspectRatio.allCases) { r in Text(r.rawValue).tag(r) }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Portrait Optical Bokeh") {
                    Picker("Bokeh Lens", selection: $app.recipe.bokehStyle) {
                        ForEach(FCBokehStyle.allCases) { s in Text(s.rawValue).tag(s) }
                    }
                    sliderRow(String(format: "Aperture f/%.1f", app.recipe.apertureFStop), value: $app.recipe.apertureFStop, range: 1.4...16.0)
                }

                Section("DSLR Detail & iPhone Photos Export") {
                    sliderRow("Capture Sharpening", value: $app.recipe.captureSharpening, range: 0...1)
                    Toggle("Apple ISO 21496-1 Adaptive HDR Gain Map", isOn: $app.recipe.embedAdaptiveHDRGainMap)
                    Toggle("Unlock iOS 27 Styles 3 (Soft Skin / Texture / Grain)", isOn: $app.recipe.unlockStyles3OnExport)
                }
            }
            .navigationTitle("FreshCam Tuning")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { app.showingControlsSheet = false }
                }
            }
        }
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, enablesSkin: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text(String(format: "%.2f", value.wrappedValue))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range) { editing in
                if !editing && enablesSkin && value.wrappedValue > 0.01 && !app.recipe.faceSmoothingEnabled {
                    app.recipe.faceSmoothingEnabled = true
                }
            }
            .tint(.yellow)
        }
    }
}
