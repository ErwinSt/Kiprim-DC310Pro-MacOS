import SwiftUI
import Charts

@main
struct KiprimControlApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 1220, minHeight: 860)
                .preferredColorScheme(.light)
        }
        .windowStyle(.automatic)
    }
}

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var connectionExpanded = true
    @State private var featuresExpanded = false
    @State private var presetsExpanded = false
    @State private var scpiExpanded = false
    @State private var automationExpanded = false
    @State private var selectedMultimeterFunction = ""
    @State private var multimeterFollowLive = true

    private func t(_ french: String, _ english: String) -> String {
        model.t(french, english)
    }

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.width < 1500

            ZStack {
                AppPalette.background.ignoresSafeArea()
                dashboardGlow

                ScrollView {
                    VStack(spacing: 16) {
                        heroPanel(compact: compact)

                        if compact {
                            VStack(spacing: 16) {
                                sidebar(compact: compact)
                                mainPanels(compact: compact)
                            }
                        } else {
                            HStack(alignment: .top, spacing: 16) {
                                sidebar(compact: compact)
                                    .frame(width: 320)
                                mainPanels(compact: compact)
                            }
                        }
                    }
                    .padding(18)
                }
                .scrollIndicators(.hidden)

                if let banner = model.headerBanner {
                    VStack {
                        HeaderBannerView(banner: banner) {
                            model.dismissBanner()
                        }
                        .padding(.top, 26)
                        .padding(.horizontal, 26)
                        Spacer()
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(10)
                }
            }
            .animation(.easeInOut(duration: 0.22), value: model.headerBanner?.id)
        }
        .task {
            model.refreshPorts()
            if selectedMultimeterFunction.isEmpty {
                selectedMultimeterFunction = model.multimeterFunction.isEmpty ? (model.multimeterSessionFunctions.first ?? "VOLT:DC") : model.multimeterFunction
            }
        }
        .onChange(of: model.isConnected) { isConnected in
            if isConnected {
                connectionExpanded = false
            } else {
                connectionExpanded = true
            }
        }
        .onChange(of: model.multimeterFunction) { function in
            guard multimeterFollowLive, !function.isEmpty else { return }
            selectedMultimeterFunction = function
        }
    }

    private var dashboardGlow: some View {
        ZStack {
            Circle()
                .fill(AppPalette.accent.opacity(0.16))
                .frame(width: 420)
                .blur(radius: 70)
                .offset(x: 360, y: -220)

            Circle()
                .fill(AppPalette.teal.opacity(0.14))
                .frame(width: 360)
                .blur(radius: 70)
                .offset(x: -340, y: 280)
        }
        .allowsHitTesting(false)
    }

    private func heroPanel(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("KIPRIM DC310Pro")
                        .font(.system(size: compact ? 34 : 38, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)

                    Text(t("Cockpit alimentation + multimètre pour macOS", "Bench power supply + multimeter cockpit for macOS"))
                        .font(.headline)
                        .foregroundStyle(Color.white.opacity(0.76))
                }

                Spacer(minLength: 0)

                VStack(alignment: .trailing, spacing: 10) {
                    Text(model.connectionSummary)
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(.white)

                    HStack(spacing: 8) {
                        Button {
                            model.refreshPorts()
                        } label: {
                            Label(t("Actualiser", "Refresh"), systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(GhostButtonStyle())

                        Button {
                            Task { await model.setOutput(enabled: false) }
                        } label: {
                        Label(t("Kill", "Kill"), systemImage: "power.circle.fill")
                        }
                        .buttonStyle(EmergencyButtonStyle())
                        .disabled(!model.isConnected || model.isBusy)
                    }
                }
            }

            HStack(spacing: 8) {
                StatusPill(text: model.isConnected ? t("Liaison active", "Link active") : t("Hors ligne", "Offline"), tint: model.isConnected ? AppPalette.success : AppPalette.danger, foreground: .white)
                StatusPill(text: model.outputEnabled ? t("Sortie ON", "Output ON") : t("Sortie OFF", "Output OFF"), tint: model.outputEnabled ? AppPalette.warning : AppPalette.panelChrome, foreground: .white)
                StatusPill(text: model.operatingModeText, tint: AppPalette.panelChrome, foreground: .white)
                StatusPill(text: model.protectionOVP ? "OVP" : t("OVP OK", "OVP OK"), tint: model.protectionOVP ? AppPalette.danger : AppPalette.panelChrome, foreground: .white)
                StatusPill(text: model.protectionOCP ? "OCP" : t("OCP OK", "OCP OK"), tint: model.protectionOCP ? AppPalette.danger : AppPalette.panelChrome, foreground: .white)
                StatusPill(text: model.protectionOTP ? "OTP" : t("OTP OK", "OTP OK"), tint: model.protectionOTP ? AppPalette.danger : AppPalette.panelChrome, foreground: .white)
            }

        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(AppPalette.hero)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private func sidebar(compact: Bool) -> some View {
        VStack(spacing: 14) {
            connectionPanel
            sourcePanel
            protectionPresetPanel
            automationPanel
            scpiConsolePanel
        }
    }

    private func mainPanels(compact: Bool) -> some View {
        VStack(spacing: 14) {
            chartsPanel(compact: compact)
            multimeterPanel(compact: compact)
        }
    }

    private var connectionPanel: some View {
        InstrumentCard(title: t("Connexion", "Connection"), icon: "cable.connector", style: .light) {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        connectionExpanded.toggle()
                    }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(model.connectionSummary)
                                .font(.system(.body, design: .monospaced))
                                .foregroundStyle(AppPalette.textPrimary)
                            Text(model.identity.isEmpty ? t("Aucune identification", "No identification") : model.identity)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(AppPalette.textMuted)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: connectionExpanded ? "chevron.up" : "chevron.down")
                            .foregroundStyle(AppPalette.textMuted)
                    }
                }
                .buttonStyle(.plain)

                if connectionExpanded {
                    VStack(alignment: .leading, spacing: 12) {
                        LabeledValue(label: t("Port préféré", "Preferred port"), value: model.selectedPort.isEmpty ? t("Aucun", "None") : model.selectedPort, monospace: true)

                        VStack(alignment: .leading, spacing: 6) {
                            sectionLabel(t("Port série", "Serial port"))
                            Picker(t("Port série", "Serial port"), selection: $model.selectedPort) {
                                Text(t("Sélectionner un port", "Select a port")).tag("")
                                ForEach(model.availablePorts, id: \.self) { port in
                                    Text(port).tag(port)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(AppPalette.inputFill)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(AppPalette.border, lineWidth: 1)
                            )
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            sectionLabel(t("Langue UI", "UI language"))
                            Picker(t("Langue UI", "UI language"), selection: $model.languagePreference) {
                                ForEach(AppLanguagePreference.allCases) { preference in
                                    Text(model.languagePreferenceTitle(preference)).tag(preference)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(AppPalette.inputFill)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(AppPalette.border, lineWidth: 1)
                            )
                        }

                        HStack(spacing: 8) {
                            Button(t("Connexion", "Connect")) {
                                Task { await model.connect() }
                            }
                            .buttonStyle(PrimaryButtonStyle())
                            .disabled(model.selectedPort.isEmpty || model.isConnected || model.isBusy)

                            Button(t("Déconnexion", "Disconnect")) {
                                Task { await model.disconnect() }
                            }
                            .buttonStyle(SoftButtonStyle())
                            .disabled(!model.isConnected)
                        }

                        LabeledValue(label: t("Identification", "Identification"), value: model.identity.isEmpty ? t("Non lue", "Not read") : model.identity, monospace: true)

                        DisclosureGroup(isExpanded: $featuresExpanded) {
                            VStack(alignment: .leading, spacing: 8) {
                                FeatureBullet(t("Pilotage live tension/courant par champ + slider", "Live voltage/current control with fields and sliders"))
                                FeatureBullet(t("Output ON/OFF et kill rapide", "Output ON/OFF and quick kill"))
                                FeatureBullet(t("OVP/OCP pilotable", "OVP/OCP control"))
                                FeatureBullet(t("Mesures groupées via MEAS:ALL / MEAS:ALL:INFO", "Grouped measurements via MEAS:ALL / MEAS:ALL:INFO"))
                                FeatureBullet(t("Historique live/pause avec défilement", "Live/pause history with scrolling"))
                                FeatureBullet(t("Presets logiciels M1-M4 persistants", "Persistent software presets M1-M4"))
                                FeatureBullet(t("Console SCPI pour extensions firmware", "SCPI console for firmware extensions"))
                            }
                            .padding(.top, 8)
                        } label: {
                            Text(t("Fonctions disponibles", "Available features"))
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(AppPalette.textPrimary)
                        }
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
    }

    private var sourcePanel: some View {
        InstrumentCard(title: t("Source", "Source"), icon: "slider.horizontal.below.square.filled.and.square", style: .light) {
            VStack(alignment: .leading, spacing: 14) {
                LiveSourceControl(
                    title: t("Tension", "Voltage"),
                    readback: model.programmedVoltageText,
                    sliderValue: Binding(
                        get: { model.voltageSliderValue },
                        set: { model.sliderChanged(kind: .voltage, value: $0) }
                    ),
                    sliderRange: 0...30,
                    sliderStep: 0.01,
                    quickStep: 0.1,
                    unit: "V",
                    text: $model.pendingVoltage,
                    apply: { Task { await model.applyVoltage() } },
                    commitSlider: { Task { await model.sliderCommit(kind: .voltage) } },
                    scheduleTextCommit: { model.scheduleLiveCommit(kind: .voltage) },
                    decrement: { Task { await model.nudge(kind: .voltage, delta: -0.1) } },
                    increment: { Task { await model.nudge(kind: .voltage, delta: 0.1) } }
                )

                LiveSourceControl(
                    title: t("Courant", "Current"),
                    readback: model.programmedCurrentText,
                    sliderValue: Binding(
                        get: { model.currentSliderValue },
                        set: { model.sliderChanged(kind: .current, value: $0) }
                    ),
                    sliderRange: 0...10,
                    sliderStep: 0.01,
                    quickStep: 0.05,
                    unit: "A",
                    text: $model.pendingCurrent,
                    apply: { Task { await model.applyCurrent() } },
                    commitSlider: { Task { await model.sliderCommit(kind: .current) } },
                    scheduleTextCommit: { model.scheduleLiveCommit(kind: .current) },
                    decrement: { Task { await model.nudge(kind: .current, delta: -0.05) } },
                    increment: { Task { await model.nudge(kind: .current, delta: 0.05) } }
                )

                OutputToggleControl(
                    isOn: model.outputEnabled,
                    disabled: !model.isConnected || model.isBusy,
                    action: { nextState in
                        Task { await model.setOutput(enabled: nextState) }
                    }
                )
            }
        }
    }

    private var protectionPresetPanel: some View {
        InstrumentCard(title: t("Protections + Presets", "Protections + Presets"), icon: "memorychip", style: .light) {
            VStack(alignment: .leading, spacing: 14) {
                collapseRow(
                    title: "OVP \(model.voltageLimitText) • OCP \(model.currentLimitText) • \(model.presets.count) \(t("presets", "presets"))",
                    expanded: $presetsExpanded
                )

                if presetsExpanded {
                    VStack(alignment: .leading, spacing: 14) {
                        LiveSourceControl(
                            title: "OVP",
                            readback: model.voltageLimitText,
                            sliderValue: Binding(
                                get: { model.voltageLimitSliderValue },
                                set: { model.sliderChanged(kind: .voltageLimit, value: $0) }
                            ),
                            sliderRange: 0...61,
                            sliderStep: 0.1,
                            quickStep: 0.1,
                            unit: "V",
                            text: $model.pendingVoltageLimit,
                            apply: { Task { await model.applyVoltageLimit() } },
                            commitSlider: { Task { await model.sliderCommit(kind: .voltageLimit) } },
                            scheduleTextCommit: { model.scheduleLiveCommit(kind: .voltageLimit) },
                            decrement: { Task { await model.nudge(kind: .voltageLimit, delta: -0.1) } },
                            increment: { Task { await model.nudge(kind: .voltageLimit, delta: 0.1) } }
                        )

                        LiveSourceControl(
                            title: "OCP",
                            readback: model.currentLimitText,
                            sliderValue: Binding(
                                get: { model.currentLimitSliderValue },
                                set: { model.sliderChanged(kind: .currentLimit, value: $0) }
                            ),
                            sliderRange: 0...10.1,
                            sliderStep: 0.01,
                            quickStep: 0.05,
                            unit: "A",
                            text: $model.pendingCurrentLimit,
                            apply: { Task { await model.applyCurrentLimit() } },
                            commitSlider: { Task { await model.sliderCommit(kind: .currentLimit) } },
                            scheduleTextCommit: { model.scheduleLiveCommit(kind: .currentLimit) },
                            decrement: { Task { await model.nudge(kind: .currentLimit, delta: -0.05) } },
                            increment: { Task { await model.nudge(kind: .currentLimit, delta: 0.05) } }
                        )

                        Divider().overlay(AppPalette.border)

                        sectionLabel(t("Presets app M1-M4", "App presets M1-M4"))
                        Text(t("La banque matérielle M1-M4 n'est pas exposée proprement en SCPI sur ce firmware. Ces presets sont le miroir logiciel de l'app.", "The hardware M1-M4 bank is not properly exposed over SCPI on this firmware. These presets are the app-side software mirror."))
                            .font(.footnote)
                            .foregroundStyle(AppPalette.textMuted)
                            .fixedSize(horizontal: false, vertical: true)

                        LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 8) {
                            ForEach(model.presets) { preset in
                                PresetCard(
                                    preset: preset,
                                    apply: { Task { await model.applyPreset(id: preset.id) } },
                                    capture: { model.capturePreset(id: preset.id) }
                                )
                            }
                        }
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
    }

    private var automationPanel: some View {
        InstrumentCard(title: t("Automatisations", "Automations"), icon: "timer", style: .light) {
            VStack(alignment: .leading, spacing: 12) {
                collapseRow(
                    title: "\(model.automationRunning ? t("Script en cours", "Script running") : t("Script local", "Local script")) • \(model.automationStatus)",
                    expanded: $automationExpanded
                )

                if automationExpanded {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Text(t("Script séquentiel avec timer.", "Sequential timer-based script."))
                                .font(.footnote)
                                .foregroundStyle(AppPalette.textMuted)
                                .fixedSize(horizontal: false, vertical: true)

                            Image(systemName: "info.circle")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(AppPalette.accent)
                                .help(automationCommandsHelp)

                            Spacer()
                        }

                        TextEditor(text: $model.automationScript)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(minHeight: 150)
                            .padding(8)
                            .background(AppPalette.inputFill)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(AppPalette.border, lineWidth: 1)
                            )
                            .help(automationCommandsHelp)

                        HStack(spacing: 8) {
                            Button(t("Lancer", "Run")) {
                                model.startAutomationScript()
                            }
                            .buttonStyle(PrimaryButtonStyle())
                            .disabled(!model.isConnected || model.automationRunning)

                            Button(t("Stop", "Stop")) {
                                model.stopAutomationScript()
                            }
                            .buttonStyle(SoftButtonStyle())
                            .disabled(!model.automationRunning)
                        }

                        StatusPill(
                            text: model.automationStatus,
                            tint: model.automationRunning ? AppPalette.warning : AppPalette.fieldStrong,
                            foreground: model.automationRunning ? .white : AppPalette.textPrimary
                        )
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
    }

    private var scpiConsolePanel: some View {
        InstrumentCard(title: t("Console SCPI", "SCPI console"), icon: "terminal", style: .light) {
            VStack(alignment: .leading, spacing: 12) {
                collapseRow(
                    title: "\(model.isConnected ? t("Lien actif", "Active link") : t("Hors ligne", "Offline")) • \(model.scpiTranscript.count) \(t("lignes", "lines"))",
                    expanded: $scpiExpanded
                )

                if scpiExpanded {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            QuickSCPIButton(title: "*IDN?") {
                                model.scpiCommandInput = "*idn?"
                                Task { await model.sendSCPICommand() }
                            }
                            QuickSCPIButton(title: "MEAS:ALL?") {
                                model.scpiCommandInput = "measure:all?"
                                Task { await model.sendSCPICommand() }
                            }
                            QuickSCPIButton(title: "MEAS:ALL:INFO?") {
                                model.scpiCommandInput = "measure:all:info?"
                                Task { await model.sendSCPICommand() }
                            }
                        }

                        HStack(spacing: 8) {
                            TextField(t("Commande SCPI...", "SCPI command..."), text: $model.scpiCommandInput)
                                .textFieldStyle(.plain)
                                .font(.system(.body, design: .monospaced))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(AppPalette.inputFill)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(AppPalette.border, lineWidth: 1)
                                )

                            Button(t("Envoyer", "Send")) {
                                Task { await model.sendSCPICommand() }
                            }
                            .buttonStyle(PrimaryButtonStyle())
                            .disabled(!model.isConnected || model.scpiCommandInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(model.scpiTranscript.reversed()) { entry in
                                    TranscriptRow(entry: entry)
                                }
                            }
                        }
                        .frame(height: 140)
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
    }

    private func chartsPanel(compact: Bool) -> some View {
        InstrumentCard(title: t("Historique labo", "Lab history"), icon: "chart.xyaxis.line", style: .dark) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Text(t("Fenêtre", "Window"))
                        .font(.headline)
                        .foregroundStyle(AppPalette.darkText)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(HistoryWindow.allCases) { window in
                                Button(window.title(model.currentLanguage)) {
                                    model.historyWindow = window
                                }
                                .buttonStyle(TimeWindowButtonStyle(isSelected: model.historyWindow == window))
                            }
                        }
                    }
                    .frame(maxWidth: compact ? .infinity : 420)

                    Spacer()

                    Button {
                        model.exportCSV()
                    } label: {
                        Label(t("CSV", "CSV"), systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(SoftDarkButtonStyle())

                    Button {
                        model.toggleGraphPause()
                    } label: {
                        Label(model.graphsPaused ? t("Reprendre live", "Resume live") : t("Pause", "Pause"), systemImage: model.graphsPaused ? "play.fill" : "pause.fill")
                    }
                    .buttonStyle(SoftDarkButtonStyle())
                }

                if model.graphsPaused && model.maxHistoryOffset > 0 {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(t("Défilement historique", "History offset")): -\(Int(model.historyOffsetSeconds)) s")
                            .font(.subheadline)
                            .foregroundStyle(AppPalette.scopeMuted)
                        Slider(
                            value: Binding(
                                get: { model.historyOffsetSeconds },
                                set: { model.historyOffsetChanged($0) }
                            ),
                            in: 0...model.maxHistoryOffset
                        )
                        .tint(AppPalette.accent)
                    }
                }

                if compact {
                    VStack(spacing: 12) {
                        voltageChartPanel
                        currentChartPanel
                        powerChartPanel
                    }
                } else {
                    VStack(spacing: 12) {
                        voltageChartPanel

                        HStack(alignment: .top, spacing: 12) {
                            currentChartPanel
                            powerChartPanel
                        }
                    }
                }

                HStack(spacing: 10) {
                    StatusPill(text: model.selectedPort.isEmpty ? t("Port inconnu", "Unknown port") : model.selectedPort, tint: AppPalette.scopePanel, foreground: AppPalette.darkText)
                    StatusPill(text: firmwareLabel, tint: AppPalette.scopePanel, foreground: AppPalette.darkText)
                    StatusPill(text: model.multimeterModeTitle, tint: AppPalette.scopePanel, foreground: AppPalette.darkText)
                    StatusPill(text: model.lastRefreshText, tint: AppPalette.scopePanel, foreground: AppPalette.darkText)
                }
            }
        }
    }

    private func multimeterPanel(compact: Bool) -> some View {
        InstrumentCard(title: t("Multimètre", "Multimeter"), icon: "waveform.badge.magnifyingglass", style: .light) {
            VStack(alignment: .leading, spacing: 14) {
                multimeterTabs

                if compact {
                    VStack(spacing: 12) {
                        multimeterInfo
                        multimeterChart
                        multimeterHistoryList
                    }
                } else {
                    HStack(alignment: .top, spacing: 16) {
                        multimeterInfo
                            .frame(width: 340, alignment: .leading)
                        VStack(spacing: 12) {
                            multimeterChart
                            multimeterHistoryList
                        }
                    }
                }
            }
        }
    }

    private var multimeterTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(model.multimeterSessions) { session in
                    Button {
                        selectedMultimeterFunction = session.function
                        multimeterFollowLive = session.function == model.multimeterFunction
                    } label: {
                        MultimeterModeTab(
                            title: session.title,
                            subtitle: session.unit.isEmpty ? session.function : session.unit,
                            tint: multimeterTint(for: session.function),
                            isSelected: session.function == effectiveMultimeterFunction,
                            isActive: session.function == model.multimeterFunction,
                            hasData: session.lastTimestamp != nil
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var multimeterInfo: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel(t("Mode multimètre", "Multimeter mode"))
            Text(selectedMultimeterSession?.title ?? t("Mode inconnu", "Unknown mode"))
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(AppPalette.textPrimary)

            Text(selectedMultimeterValueText)
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .foregroundStyle(selectedMultimeterTint)
                .textSelection(.enabled)

            Text(selectedMultimeterDescription)
                .font(.subheadline)
                .foregroundStyle(AppPalette.textMuted)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                StatusPill(text: model.multimeterFunction == effectiveMultimeterFunction ? t("Mode actif", "Active mode") : t("Historique session", "Session history"), tint: model.multimeterFunction == effectiveMultimeterFunction ? selectedMultimeterTint : AppPalette.fieldStrong, foreground: model.multimeterFunction == effectiveMultimeterFunction ? .white : AppPalette.textPrimary)
                StatusPill(text: multimeterFollowLive ? t("Suivi auto", "Auto follow") : t("Vue libre", "Manual view"), tint: multimeterFollowLive ? AppPalette.accent : AppPalette.fieldStrong, foreground: multimeterFollowLive ? .white : AppPalette.textPrimary)
            }

            HStack(spacing: 8) {
                Button(t("Suivre mode actif", "Follow active mode")) {
                    multimeterFollowLive = true
                    if !model.multimeterFunction.isEmpty {
                        selectedMultimeterFunction = model.multimeterFunction
                    }
                }
                .buttonStyle(PrimaryButtonStyle(compact: true))

                Button(t("Exporter CSV", "Export CSV")) {
                    model.exportMultimeterCSV(function: effectiveMultimeterFunction)
                }
                .buttonStyle(SoftButtonStyle())
            }

            LabeledValue(label: t("Fonction", "Function"), value: effectiveMultimeterFunction, monospace: true)
            LabeledValue(label: t("Configuration", "Configuration"), value: selectedMultimeterSession?.configuration.isEmpty == false ? (selectedMultimeterSession?.configuration ?? "") : t("N/D", "N/A"), monospace: true)
            LabeledValue(label: t("Dernière lecture", "Last reading"), value: selectedMultimeterLastSeenText, monospace: false)
            LabeledValue(label: t("Pilotage mode", "Mode control"), value: model.multimeterRemoteControlText, monospace: false)
        }
    }

    private var multimeterChart: some View {
        LabChartPanel(
            title: t("Historique multimètre", "Multimeter history"),
            subtitle: selectedMultimeterSession?.title ?? t("Session", "Session"),
            liveValue: selectedMultimeterValueText,
            liveSecondary: "\(selectedMultimeterLastSeenText) • \(selectedMultimeterSession?.events.count ?? 0) \(t("évts", "events"))",
            unit: selectedMultimeterSession?.unit.isEmpty == false ? (selectedMultimeterSession?.unit ?? "-") : "-",
            primary: model.filteredMultimeterHistory(for: effectiveMultimeterFunction),
            primaryTint: selectedMultimeterTint,
            primaryLabel: t("Lecture", "Reading"),
            emphasize: true,
            badges: [
                ChartBadge(text: selectedMultimeterSession?.title ?? t("Multimètre", "Multimeter"), tint: selectedMultimeterTint),
                ChartBadge(text: model.multimeterFunction == effectiveMultimeterFunction ? t("Live actif", "Live active") : t("Session archivée", "Archived session"), tint: model.multimeterFunction == effectiveMultimeterFunction ? AppPalette.success : AppPalette.scopeShell, foreground: model.multimeterFunction == effectiveMultimeterFunction ? .white : AppPalette.darkText),
                stabilityBadge(for: model.filteredMultimeterHistory(for: effectiveMultimeterFunction), unit: selectedMultimeterSession?.unit ?? "-", threshold: multimeterThreshold(for: effectiveMultimeterFunction))
            ],
            emptyTitle: t("Pas de lecture distante disponible", "No remote reading available"),
            emptyBody: t("Le firmware expose le mode, mais pas de valeur SCPI exploitable pour cette fonction.", "Firmware exposes the mode, but no usable SCPI reading is available for this function.")
        )
    }

    private var multimeterHistoryList: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(t("Historique de session", "Session history"))
                    .font(.headline)
                    .foregroundStyle(AppPalette.textPrimary)
                Spacer()
                Text("\(selectedMultimeterSession?.events.count ?? 0) \(t("évts", "events"))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppPalette.textMuted)
            }

            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(Array(model.recentMultimeterEvents(for: effectiveMultimeterFunction, limit: 16).enumerated()), id: \.offset) { index, event in
                        MultimeterReadingRow(
                            timestamp: event.timestamp,
                            rawText: event.rawText,
                            value: event.value,
                            function: effectiveMultimeterFunction,
                            unit: selectedMultimeterSession?.unit ?? "",
                            tint: selectedMultimeterTint,
                            delta: readingDelta(at: index)
                        )
                    }
                }
            }
            .frame(minHeight: 160, maxHeight: 220)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(AppPalette.inputFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(AppPalette.border, lineWidth: 1)
        )
    }

    private var firmwareLabel: String {
        let parts = model.identity.split(separator: ",")
        return parts.last.map(String.init) ?? "-"
    }

    private var selectedMultimeterSession: MultimeterSession? {
        model.multimeterSession(for: effectiveMultimeterFunction)
    }

    private var effectiveMultimeterFunction: String {
        if !selectedMultimeterFunction.isEmpty {
            return selectedMultimeterFunction
        }
        if !model.multimeterFunction.isEmpty {
            return model.multimeterFunction
        }
        return model.multimeterSessionFunctions.first ?? "VOLT:DC"
    }

    private var selectedMultimeterValueText: String {
        if let value = selectedMultimeterSession?.lastValue {
            return AppModel.readableMeasurement(
                value,
                function: effectiveMultimeterFunction,
                unit: (selectedMultimeterSession?.unit).flatMap { $0.isEmpty ? nil : $0 } ?? ""
            )
        }
        if let raw = selectedMultimeterSession?.lastRawReading, !raw.isEmpty {
            return raw
        }
        return t("Aucune lecture", "No reading")
    }

    private var selectedMultimeterLastSeenText: String {
        guard let date = selectedMultimeterSession?.lastTimestamp else { return t("Jamais vu", "Never seen") }
        return DateFormatter.localizedString(from: date, dateStyle: .none, timeStyle: .medium)
    }

    private var selectedMultimeterDescription: String {
        if let raw = selectedMultimeterSession?.lastRawReading, raw.uppercased().contains("OL") {
            return t("Circuit ouvert détecté. Les événements OL sont désormais conservés dans l’historique de session, et les vraies mesures de résistance alimentent le graphe dès qu’une valeur numérique apparaît.", "Open circuit detected. OL events are now preserved in session history, and real resistance measurements feed the chart as soon as a numeric value appears.")
        }
        if model.multimeterFunction == effectiveMultimeterFunction {
            return t("Mode détecté en face avant. Les données s’actualisent sur ce panneau en temps réel.", "Mode detected from the front panel. Data updates in real time on this panel.")
        }
        return t("Vue d’historique de session. Ce mode n’est pas actif actuellement, mais tu peux revoir ses lectures et exporter ses données.", "Session history view. This mode is not currently active, but you can review its readings and export its data.")
    }

    private var selectedMultimeterTint: Color {
        multimeterTint(for: effectiveMultimeterFunction)
    }

    private func multimeterTint(for function: String) -> Color {
        switch function.uppercased() {
        case "VOLT:DC", "VOLT:AC": AppPalette.voltage
        case "CURR:DC", "CURR:AC": AppPalette.current
        case "RES": AppPalette.ohm
        case "CONT": AppPalette.success
        case "DIOD": AppPalette.danger
        case "CAP": AppPalette.teal
        default: AppPalette.textPrimary
        }
    }

    private var voltageChartPanel: some View {
        LabChartPanel(
            title: t("Sortie tension", "Output voltage"),
            subtitle: t("Mesurée + consigne", "Measured + setpoint"),
            liveValue: model.measuredVoltageText,
            liveSecondary: "\(t("Set", "Set")) \(model.programmedVoltageText)",
            unit: "V",
            primary: model.filteredVoltageHistory,
            primaryTint: AppPalette.voltage,
            primaryLabel: t("Mesurée", "Measured"),
            reference: model.filteredVoltageSetpointHistory,
            referenceTint: AppPalette.referenceVoltage,
            referenceLabel: t("Consigne", "Setpoint"),
            emphasize: true,
            badges: [
                regulationBadge,
                stabilityBadge(for: model.filteredVoltageHistory, unit: "V", threshold: 0.06),
                deltaBadge(for: model.filteredVoltageHistory, unit: "V", threshold: 0.01, positiveTint: AppPalette.success, negativeTint: AppPalette.danger)
            ].compactMap { $0 }
        )
    }

    private var currentChartPanel: some View {
        LabChartPanel(
            title: t("Sortie courant", "Output current"),
            subtitle: t("Mesuré + consigne", "Measured + setpoint"),
            liveValue: model.measuredCurrentText,
            liveSecondary: "\(t("Set", "Set")) \(model.programmedCurrentText)",
            unit: "A",
            primary: model.filteredCurrentHistory,
            primaryTint: AppPalette.current,
            primaryLabel: t("Mesuré", "Measured"),
            reference: model.filteredCurrentSetpointHistory,
            referenceTint: AppPalette.referenceCurrent,
            referenceLabel: t("Consigne", "Setpoint"),
            badges: [
                outputBadge,
                stabilityBadge(for: model.filteredCurrentHistory, unit: "A", threshold: 0.02),
                deltaBadge(for: model.filteredCurrentHistory, unit: "A", threshold: 0.005, positiveTint: AppPalette.success, negativeTint: AppPalette.danger)
            ].compactMap { $0 }
        )
    }

    private var powerChartPanel: some View {
        LabChartPanel(
            title: t("Puissance", "Power"),
            subtitle: t("Mesure instantanée", "Instantaneous measurement"),
            liveValue: model.measuredPowerText,
            liveSecondary: "\(model.outputEnabled ? t("Sortie ON", "Output ON") : t("Sortie OFF", "Output OFF")) • \(model.operatingModeText)",
            unit: "W",
            primary: model.filteredPowerHistory,
            primaryTint: AppPalette.warning,
            primaryLabel: t("Puissance", "Power"),
            badges: [
                outputBadge,
                stabilityBadge(for: model.filteredPowerHistory, unit: "W", threshold: 0.08),
                deltaBadge(for: model.filteredPowerHistory, unit: "W", threshold: 0.03, positiveTint: AppPalette.success, negativeTint: AppPalette.danger)
            ].compactMap { $0 }
        )
    }

    private var outputBadge: ChartBadge {
        ChartBadge(
            text: model.outputEnabled ? t("Sortie ON", "Output ON") : t("Sortie OFF", "Output OFF"),
            tint: model.outputEnabled ? AppPalette.success : AppPalette.danger
        )
    }

    private var regulationBadge: ChartBadge {
        ChartBadge(
            text: model.operatingModeText,
            tint: model.operatingModeText == "CC" ? AppPalette.warning : AppPalette.scopeShell,
            foreground: .white
        )
    }

    private func multimeterThreshold(for function: String) -> Double {
        switch function.uppercased() {
        case "VOLT:DC", "VOLT:AC": 0.06
        case "CURR:DC", "CURR:AC": 0.02
        case "RES": 0.4
        case "CAP": 0.15
        default: 0.05
        }
    }

    private func readingDelta(at index: Int) -> Double? {
        let readings = model.recentMultimeterEvents(for: effectiveMultimeterFunction, limit: 16)
        guard index + 1 < readings.count,
              let current = readings[index].value,
              let previous = readings[index + 1].value else { return nil }
        return current - previous
    }

    private func stabilityBadge(for samples: [HistorySample], unit: String, threshold: Double) -> ChartBadge {
        let recent = samples.sorted { $0.timestamp < $1.timestamp }.suffix(6).map(\.value)
        guard recent.count >= 3 else {
            return ChartBadge(text: t("Acquisition", "Acquisition"), tint: AppPalette.scopeShell, foreground: AppPalette.darkText)
        }

        let spread = (recent.max() ?? 0) - (recent.min() ?? 0)
        let stable = spread <= threshold
        return ChartBadge(
            text: stable ? t("Stable", "Stable") : t("Spike", "Spike"),
            tint: stable ? AppPalette.success : AppPalette.warning
        )
    }

    private func deltaBadge(for samples: [HistorySample], unit: String, threshold: Double, positiveTint: Color, negativeTint: Color) -> ChartBadge? {
        let ordered = samples.sorted { $0.timestamp < $1.timestamp }
        guard ordered.count >= 2 else { return nil }

        let delta = ordered[ordered.count - 1].value - ordered[ordered.count - 2].value
        let magnitude = abs(delta)
        let arrow: String
        let tint: Color

        if magnitude < threshold {
            arrow = "→"
            tint = AppPalette.scopeShell
        } else if delta > 0 {
            arrow = "↑"
            tint = positiveTint
        } else {
            arrow = "↓"
            tint = negativeTint
        }

        return ChartBadge(
            text: "Δ \(arrow) \(AppModel.display(magnitude)) \(unit)",
            tint: tint,
            foreground: magnitude < threshold ? AppPalette.darkText : .white
        )
    }

    private func collapseRow(title: String, expanded: Binding<Bool>) -> some View {
        Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                expanded.wrappedValue.toggle()
            }
        } label: {
            HStack(spacing: 10) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppPalette.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)

                Image(systemName: expanded.wrappedValue ? "chevron.up" : "chevron.down")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(AppPalette.textMuted)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background(AppPalette.fieldStrong)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(AppPalette.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var automationCommandsHelp: String {
        """
        \(t("Commandes disponibles", "Available commands")):
        \(t("wait <secondes>", "wait <seconds>"))
        output on|off
        \(t("voltage <valeur>", "voltage <value>"))
        \(t("current <valeur>", "current <value>"))
        \(t("ovp <valeur>", "ovp <value>"))
        \(t("ocp <valeur>", "ocp <value>"))
        preset <1-4>
        poll

        \(t("Exemple", "Example")):
        output on
        voltage 5.000
        current 1.000
        wait 10
        output off
        """
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .tracking(0.8)
            .foregroundStyle(AppPalette.textMuted)
    }
}

private enum InstrumentCardStyle {
    case light
    case dark
}

private struct InstrumentCard<Content: View>: View {
    let title: String
    let icon: String
    let style: InstrumentCardStyle
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                Text(title)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
            }
            .foregroundStyle(style == .dark ? AppPalette.darkText : AppPalette.textPrimary)

            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(style == .dark ? AppPalette.scopeShell : AppPalette.panel)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(style == .dark ? AppPalette.scopeBorder : AppPalette.border, lineWidth: 1)
        )
    }
}

private struct LabeledValue: View {
    let label: String
    let value: String
    let monospace: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label.uppercased())
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(AppPalette.textMuted)
            Text(value)
                .font(monospace ? .system(.body, design: .monospaced) : .body)
                .foregroundStyle(AppPalette.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(AppPalette.inputFill)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(AppPalette.border, lineWidth: 1)
                )
        }
    }
}

private struct LiveSourceControl: View {
    @EnvironmentObject private var model: AppModel
    let title: String
    let readback: String
    @Binding var sliderValue: Double
    let sliderRange: ClosedRange<Double>
    let sliderStep: Double
    let quickStep: Double
    let unit: String
    @Binding var text: String
    let apply: () -> Void
    let commitSlider: () -> Void
    let scheduleTextCommit: () -> Void
    let decrement: () -> Void
    let increment: () -> Void

    private func t(_ french: String, _ english: String) -> String {
        model.t(french, english)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(AppPalette.textMuted)

            Text("\(t("Actuel", "Current")): \(readback)")
                .font(.caption)
                .foregroundStyle(AppPalette.textMuted)

            Slider(
                value: $sliderValue,
                in: sliderRange,
                step: sliderStep,
                onEditingChanged: { editing in
                    if !editing { commitSlider() }
                }
            )
            .tint(AppPalette.accent)

            HStack(spacing: 8) {
                QuickStepButton(symbol: "minus", step: quickStep, action: decrement)

                TextField("0.000", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(AppPalette.textPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(AppPalette.inputFill)
                    .onSubmit(apply)
                    .onChange(of: text) { _ in
                        scheduleTextCommit()
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(AppPalette.border, lineWidth: 1)
                    )

                Text(unit)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(AppPalette.textMuted)

                QuickStepButton(symbol: "plus", step: quickStep, action: increment)
            }
        }
    }
}

private struct QuickStepButton: View {
    let symbol: String
    let step: Double
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .bold))
                Text(AppModel.display(step))
                    .font(.system(size: 10, weight: .bold, design: .rounded))
            }
            .foregroundStyle(AppPalette.textPrimary)
            .frame(width: 42, height: 46)
            .background(AppPalette.fieldStrong)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(AppPalette.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

private struct MultimeterModeTab: View {
    @EnvironmentObject private var model: AppModel
    let title: String
    let subtitle: String
    let tint: Color
    let isSelected: Bool
    let isActive: Bool
    let hasData: Bool

    private func t(_ french: String, _ english: String) -> String {
        model.t(french, english)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(isActive ? AppPalette.success : (hasData ? tint : AppPalette.border))
                    .frame(width: 8, height: 8)
                Text(title)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(isSelected ? .white : AppPalette.textPrimary)
                    .lineLimit(1)
            }

            Text(isActive ? "\(t("Actif", "Active")) • \(subtitle)" : (hasData ? "\(t("Session", "Session")) • \(subtitle)" : "\(t("Inactif", "Inactive")) • \(subtitle)"))
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(isSelected ? Color.white.opacity(0.82) : AppPalette.textMuted)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(minWidth: 118, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isSelected ? tint : AppPalette.inputFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(isSelected ? tint.opacity(0.35) : AppPalette.border, lineWidth: 1)
        )
    }
}

private struct MultimeterReadingRow: View {
    let timestamp: Date
    let rawText: String
    let value: Double?
    let function: String
    let unit: String
    let tint: Color
    let delta: Double?

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(tint)
                .frame(width: 8, height: 8)

            Text(DateFormatter.localizedString(from: timestamp, dateStyle: .none, timeStyle: .medium))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(AppPalette.textMuted)
                .frame(width: 86, alignment: .leading)

            Text(displayText)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(value == nil ? AppPalette.textMuted : AppPalette.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let delta {
                Text(deltaLabel(delta))
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(deltaColor(delta))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(deltaColor(delta).opacity(0.12))
                    )
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AppPalette.inputFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(AppPalette.border, lineWidth: 1)
        )
    }

    private func deltaLabel(_ delta: Double) -> String {
        let arrow = delta > 0 ? "↑" : delta < 0 ? "↓" : "→"
        return "\(arrow) \(AppModel.display(abs(delta)))"
    }

    private func deltaColor(_ delta: Double) -> Color {
        if abs(delta) < 0.0005 { return AppPalette.textMuted }
        return delta > 0 ? AppPalette.success : AppPalette.danger
    }

    private var displayText: String {
        if let value {
            return AppModel.readableMeasurement(value, function: function, unit: unit)
        }
        return rawText
    }
}

private struct PresetCard: View {
    @EnvironmentObject private var model: AppModel
    let preset: AppPreset
    let apply: () -> Void
    let capture: () -> Void

    private func t(_ french: String, _ english: String) -> String {
        model.t(french, english)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(preset.name)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(AppPalette.textPrimary)
                Spacer()
                Button(t("Sauver", "Save"), action: capture)
                    .buttonStyle(ChipButtonStyle())
            }

            Text("\(AppModel.display(preset.voltage)) V • \(AppModel.display(preset.current)) A")
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(AppPalette.textPrimary)

            Text("OVP \(AppModel.display(preset.voltageLimit)) V • OCP \(AppModel.display(preset.currentLimit)) A")
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(AppPalette.textMuted)

            Button(t("Rappeler", "Recall"), action: apply)
                .buttonStyle(SoftButtonStyle(expand: true))
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(AppPalette.inputFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(AppPalette.border, lineWidth: 1)
        )
    }
}

private struct QuickSCPIButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .buttonStyle(ChipButtonStyle())
    }
}

private struct TranscriptRow: View {
    let entry: SCPITranscriptEntry

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(timestamp)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(AppPalette.textMuted)
                .frame(width: 58, alignment: .leading)

            Text(prefix)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(prefixColor)
                .frame(width: 26, alignment: .leading)

            Text(entry.text)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(AppPalette.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(AppPalette.inputFill)
        )
    }

    private var timestamp: String {
        TranscriptRow.formatter.string(from: entry.timestamp)
    }

    private var prefix: String {
        switch entry.direction {
        case .command: "TX"
        case .response: "RX"
        case .info: "SYS"
        }
    }

    private var prefixColor: Color {
        switch entry.direction {
        case .command: AppPalette.accent
        case .response: AppPalette.success
        case .info: AppPalette.warning
        }
    }

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .medium
        return formatter
    }()
}

private struct LabChartPanel: View {
    @EnvironmentObject private var model: AppModel
    let title: String
    let subtitle: String
    var liveValue: String? = nil
    var liveSecondary: String? = nil
    let unit: String
    let primary: [HistorySample]
    let primaryTint: Color
    let primaryLabel: String
    var reference: [HistorySample] = []
    var referenceTint: Color = AppPalette.scopeMuted
    var referenceLabel: String = "Reference"
    var emphasize = false
    var badges: [ChartBadge] = []
    var emptyTitle = "Awaiting data"
    var emptyBody = "The chart fills while polling is active."

    private var orderedPrimary: [HistorySample] { primary.sorted { $0.timestamp < $1.timestamp } }
    private var orderedReference: [HistorySample] { reference.sorted { $0.timestamp < $1.timestamp } }

    private func t(_ french: String, _ english: String) -> String {
        model.t(french, english)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(AppPalette.darkText)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(AppPalette.scopeMuted)
                }
                Spacer()
                if let liveValue {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(liveValue)
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundStyle(primaryTint)
                        if let liveSecondary {
                            Text(liveSecondary)
                                .font(.caption)
                                .foregroundStyle(AppPalette.scopeMuted)
                        }
                    }
                }
                Spacer()
                HStack(spacing: 8) {
                    LegendChip(label: primaryLabel, tint: primaryTint)
                    if !orderedReference.isEmpty {
                        LegendChip(label: referenceLabel, tint: referenceTint)
                    }
                }
            }

            if orderedPrimary.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(emptyTitle)
                        .font(.headline)
                        .foregroundStyle(AppPalette.darkText)
                    Text(emptyBody)
                        .font(.subheadline)
                        .foregroundStyle(AppPalette.scopeMuted)
                }
                .frame(maxWidth: .infinity, minHeight: 220, alignment: .leading)
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(AppPalette.scopePanel)
                )
            } else {
                ZStack(alignment: .topLeading) {
                    Chart {
                        if let lastPrimary = orderedPrimary.last {
                            RuleMark(y: .value(t("Dernier", "Latest"), lastPrimary.value))
                                .foregroundStyle(primaryTint.opacity(0.22))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 5]))
                        }

                        if let lastReference = orderedReference.last {
                            RuleMark(y: .value(t("Consigne", "Setpoint"), lastReference.value))
                                .foregroundStyle(referenceTint.opacity(0.18))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 6]))
                        }

                        ForEach(orderedPrimary) { sample in
                            AreaMark(
                                x: .value(t("Temps", "Time"), sample.timestamp),
                                y: .value(unit, sample.value)
                            )
                            .interpolationMethod(.stepCenter)
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [primaryTint.opacity(0.22), primaryTint.opacity(0.02)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        }

                        ForEach(orderedPrimary) { sample in
                            LineMark(
                                x: .value(t("Temps", "Time"), sample.timestamp),
                                y: .value(unit, sample.value)
                            )
                            .interpolationMethod(.stepCenter)
                            .foregroundStyle(primaryTint)
                            .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                        }

                        ForEach(orderedReference) { sample in
                            LineMark(
                                x: .value(t("Temps", "Time"), sample.timestamp),
                                y: .value(unit, sample.value)
                            )
                            .interpolationMethod(.stepCenter)
                            .foregroundStyle(referenceTint)
                            .lineStyle(StrokeStyle(lineWidth: 2.2, dash: [10, 5]))
                        }

                        if let lastPrimary = orderedPrimary.last {
                            PointMark(
                                x: .value(t("Temps", "Time"), lastPrimary.timestamp),
                                y: .value(unit, lastPrimary.value)
                            )
                            .foregroundStyle(primaryTint)
                            .symbolSize(46)
                        }

                        if let lastReference = orderedReference.last {
                            PointMark(
                                x: .value(t("Temps", "Time"), lastReference.timestamp),
                                y: .value(unit, lastReference.value)
                            )
                            .foregroundStyle(referenceTint)
                            .symbol(Circle().strokeBorder(lineWidth: 2))
                            .symbolSize(52)
                        }
                    }
                    .chartXScale(domain: xDomain)
                    .chartYAxis {
                        AxisMarks(position: .leading, values: .automatic(desiredCount: emphasize ? 7 : 6)) { _ in
                            AxisGridLine().foregroundStyle(AppPalette.scopeGrid)
                            AxisTick().foregroundStyle(AppPalette.scopeMuted)
                            AxisValueLabel().foregroundStyle(AppPalette.scopeMuted)
                        }
                    }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: emphasize ? 7 : 6)) { _ in
                            AxisGridLine().foregroundStyle(AppPalette.scopeGrid)
                            AxisTick().foregroundStyle(AppPalette.scopeMuted)
                            AxisValueLabel(format: .dateTime.hour().minute().second())
                                .foregroundStyle(AppPalette.scopeMuted)
                        }
                    }
                    .chartPlotStyle { plot in
                        plot
                            .background(AppPalette.scopePlot)
                            .border(AppPalette.scopeGrid, width: 0.8)
                    }
                    .frame(minHeight: emphasize ? 300 : 220)

                    if !badges.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(badges) { badge in
                                    ChartBadgeView(badge: badge)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                StatChip(label: t("Min", "Min"), value: statString(minValue))
                StatChip(label: t("Max", "Max"), value: statString(maxValue))
                StatChip(label: t("Moy", "Avg"), value: statString(avgValue))
                Spacer()
                StatChip(label: t("Dernier", "Latest"), value: statString(orderedPrimary.last?.value ?? 0))
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(AppPalette.scopePanel)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(AppPalette.scopeBorder, lineWidth: 1)
        )
    }

    private var xDomain: ClosedRange<Date> {
        let first = orderedPrimary.first?.timestamp ?? Date()
        let last = orderedPrimary.last?.timestamp ?? first.addingTimeInterval(1)
        return first...(last > first ? last : first.addingTimeInterval(1))
    }

    private var minValue: Double { orderedPrimary.map(\.value).min() ?? 0 }
    private var maxValue: Double { orderedPrimary.map(\.value).max() ?? 0 }
    private var avgValue: Double {
        guard !orderedPrimary.isEmpty else { return 0 }
        return orderedPrimary.map(\.value).reduce(0, +) / Double(orderedPrimary.count)
    }

    private func statString(_ value: Double) -> String {
        "\(AppModel.display(value)) \(unit)"
    }
}

private struct ChartBadge: Identifiable {
    let id = UUID()
    let text: String
    let tint: Color
    var foreground: Color = .white
}

private struct ChartBadgeView: View {
    let badge: ChartBadge

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(badge.foreground.opacity(0.92))
                .frame(width: 6, height: 6)

            Text(badge.text)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(badge.foreground)
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            Capsule(style: .continuous)
                .fill(badge.tint.opacity(0.88))
        )
        .overlay(
            Capsule(style: .continuous)
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        )
    }
}

private struct FeatureBullet: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(AppPalette.accent)
                .frame(width: 6, height: 6)
                .padding(.top, 6)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(AppPalette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct StatusPill: View {
    let text: String
    let tint: Color
    let foreground: Color

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(foreground)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule(style: .continuous).fill(tint))
    }
}

private struct HeaderBannerView: View {
    let banner: HeaderBanner
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: iconName)
                .foregroundStyle(.white)
            Text(banner.message)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(8)
                    .background(Color.white.opacity(0.12))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(background)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
        )
    }

    private var iconName: String {
        switch banner.style {
        case .info:
            "info.circle.fill"
        case .warning:
            "exclamationmark.triangle.fill"
        case .error:
            "xmark.octagon.fill"
        }
    }

    private var background: Color {
        switch banner.style {
        case .info:
            AppPalette.accent
        case .warning:
            AppPalette.warning
        case .error:
            AppPalette.danger
        }
    }
}

private struct LegendChip: View {
    let label: String
    let tint: Color

    var body: some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(tint)
                .frame(width: 14, height: 6)
            Text(label)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(AppPalette.darkText)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Capsule(style: .continuous).fill(AppPalette.scopeShell.opacity(0.96)))
        .overlay(
            Capsule(style: .continuous)
                .stroke(tint.opacity(0.35), lineWidth: 1)
        )
    }
}

private struct StatChip: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased())
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(AppPalette.scopeMuted)
            Text(value)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(AppPalette.darkText)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(AppPalette.scopeShell)
        )
    }
}

private struct PrimaryButtonStyle: ButtonStyle {
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 13 : 14, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, compact ? 12 : 14)
            .padding(.vertical, compact ? 9 : 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(AppPalette.accent)
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

private struct SoftButtonStyle: ButtonStyle {
    var expand = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .foregroundStyle(AppPalette.textPrimary)
            .frame(maxWidth: expand ? .infinity : nil)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(AppPalette.inputFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(AppPalette.border, lineWidth: 1)
            )
    }
}

private struct SoftDarkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .foregroundStyle(AppPalette.darkText)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(AppPalette.scopePanel)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(AppPalette.scopeBorder, lineWidth: 1)
            )
    }
}

private struct TimeWindowButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .foregroundStyle(isSelected ? .white : AppPalette.darkText)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                Capsule(style: .continuous)
                    .fill(isSelected ? AppPalette.accent : AppPalette.scopePanel)
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(isSelected ? AppPalette.accent.opacity(0.25) : AppPalette.scopeBorder, lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.9 : 1)
    }
}

private struct OutputToggleControl: View {
    @EnvironmentObject private var model: AppModel
    let isOn: Bool
    let disabled: Bool
    let action: (Bool) -> Void

    private func t(_ french: String, _ english: String) -> String {
        model.t(french, english)
    }

    var body: some View {
        GeometryReader { proxy in
            let fullWidth = max(proxy.size.width, 220)
            let segmentWidth = (fullWidth - 6) / 2

            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(isOn ? AppPalette.success.opacity(0.18) : AppPalette.danger.opacity(0.16))

                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: isOn
                                ? [AppPalette.success, AppPalette.teal]
                                : [AppPalette.danger, Color(red: 0.96, green: 0.42, blue: 0.37)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: segmentWidth)
                    .offset(x: isOn ? 3 : segmentWidth + 3)
                    .shadow(color: (isOn ? AppPalette.success : AppPalette.danger).opacity(0.28), radius: 10, y: 4)

                HStack(spacing: 0) {
                    outputSegment(title: t("Activer", "Enable"), icon: "bolt.fill", active: isOn) {
                        action(true)
                    }
                    outputSegment(title: t("Couper", "Disable"), icon: "bolt.slash.fill", active: !isOn) {
                        action(false)
                    }
                }
            }
            .overlay(
                Capsule(style: .continuous)
                    .stroke(AppPalette.border, lineWidth: 1)
            )
        }
        .frame(height: 52)
        .opacity(disabled ? 0.55 : 1)
        .allowsHitTesting(!disabled)
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: isOn)
    }

    private func outputSegment(title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .bold))
                Text(title)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
            }
            .foregroundStyle(active ? .white : AppPalette.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct ChipButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(AppPalette.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Capsule(style: .continuous).fill(AppPalette.fieldStrong))
    }
}

private struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(AppPalette.panelChrome)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.white.opacity(0.16), lineWidth: 1)
            )
    }
}

private struct EmergencyButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(AppPalette.danger)
            )
    }
}

private enum AppPalette {
    static let background = LinearGradient(
        colors: [
            Color(red: 0.95, green: 0.97, blue: 0.99),
            Color(red: 0.90, green: 0.95, blue: 0.98)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    static let hero = LinearGradient(
        colors: [
            Color(red: 0.05, green: 0.11, blue: 0.20),
            Color(red: 0.10, green: 0.29, blue: 0.52)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    static let panel = Color(red: 0.975, green: 0.980, blue: 0.992)
    static let inputFill = Color.white
    static let fieldStrong = Color(red: 0.92, green: 0.95, blue: 0.98)
    static let border = Color(red: 0.84, green: 0.88, blue: 0.92)
    static let accent = Color(red: 0.13, green: 0.45, blue: 0.96)
    static let teal = Color(red: 0.00, green: 0.71, blue: 0.66)
    static let success = Color(red: 0.11, green: 0.70, blue: 0.49)
    static let warning = Color(red: 0.95, green: 0.60, blue: 0.13)
    static let danger = Color(red: 0.91, green: 0.27, blue: 0.24)
    static let voltage = Color(red: 0.14, green: 0.57, blue: 0.96)
    static let current = Color(red: 0.96, green: 0.49, blue: 0.10)
    static let setpointVoltage = Color(red: 0.45, green: 0.52, blue: 0.98)
    static let referenceVoltage = Color(red: 0.95, green: 0.91, blue: 0.18)
    static let referenceCurrent = Color(red: 0.16, green: 0.87, blue: 0.84)
    static let ohm = Color(red: 0.58, green: 0.33, blue: 0.90)
    static let textPrimary = Color(red: 0.09, green: 0.14, blue: 0.22)
    static let textMuted = Color(red: 0.30, green: 0.36, blue: 0.46)
    static let panelChrome = Color.white.opacity(0.18)
    static let scopeShell = Color(red: 0.08, green: 0.10, blue: 0.15)
    static let scopePanel = Color(red: 0.11, green: 0.13, blue: 0.19)
    static let scopePlot = Color(red: 0.07, green: 0.08, blue: 0.12)
    static let scopeBorder = Color(red: 0.22, green: 0.25, blue: 0.32)
    static let scopeGrid = Color(red: 0.20, green: 0.24, blue: 0.32)
    static let darkText = Color(red: 0.95, green: 0.97, blue: 1.00)
    static let scopeMuted = Color(red: 0.70, green: 0.76, blue: 0.86)
}
