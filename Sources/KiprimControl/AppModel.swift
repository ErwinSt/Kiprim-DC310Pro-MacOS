import Foundation
import SwiftUI
import AppKit

struct HistorySample: Identifiable {
    let id = UUID()
    let timestamp: Date
    let value: Double
}

enum AppLanguage: String {
    case french
    case english
}

enum AppLanguagePreference: String, CaseIterable, Identifiable {
    case system
    case french
    case english

    var id: String { rawValue }
}

struct SCPITranscriptEntry: Identifiable {
    enum Direction {
        case command
        case response
        case info
    }

    let id = UUID()
    let timestamp: Date
    let direction: Direction
    let text: String
}

enum HistoryWindow: CaseIterable, Identifiable {
    case thirtySeconds
    case twoMinutes
    case fiveMinutes
    case fifteenMinutes
    case all

    var id: String {
        switch self {
        case .thirtySeconds: "thirtySeconds"
        case .twoMinutes: "twoMinutes"
        case .fiveMinutes: "fiveMinutes"
        case .fifteenMinutes: "fifteenMinutes"
        case .all: "all"
        }
    }

    var duration: TimeInterval? {
        switch self {
        case .thirtySeconds: 30
        case .twoMinutes: 120
        case .fiveMinutes: 300
        case .fifteenMinutes: 900
        case .all: nil
        }
    }

    func title(_ language: AppLanguage) -> String {
        switch self {
        case .thirtySeconds: "30 s"
        case .twoMinutes: "2 min"
        case .fiveMinutes: "5 min"
        case .fifteenMinutes: "15 min"
        case .all: language == .french ? "Tout" : "All"
        }
    }
}

struct AppPreset: Identifiable, Codable {
    let id: Int
    var name: String
    var voltage: Double
    var current: Double
    var voltageLimit: Double
    var currentLimit: Double
}

struct HeaderBanner: Identifiable {
    enum Style {
        case info
        case warning
        case error
    }

    let id = UUID()
    let style: Style
    let message: String
}

struct MultimeterSession: Identifiable {
    let function: String
    var title: String
    var configuration: String
    var unit: String
    var lastValue: Double?
    var lastRawReading: String?
    var lastTimestamp: Date?
    var history: [HistorySample]
    var events: [MultimeterEvent]

    var id: String { function }
    var sampleCount: Int { history.count }
}

struct MultimeterEvent: Identifiable {
    let id = UUID()
    let timestamp: Date
    let rawText: String
    let value: Double?
}

struct AutomationScriptCommand: Identifiable {
    enum Action {
        case wait(TimeInterval)
        case output(Bool)
        case voltage(Double)
        case current(Double)
        case voltageLimit(Double)
        case currentLimit(Double)
        case preset(Int)
        case poll
    }

    let id = UUID()
    let sourceLine: Int
    let action: Action
}

@MainActor
final class AppModel: ObservableObject {
    @Published var availablePorts: [String] = []
    @Published var selectedPort = "" {
        didSet {
            guard selectedPort != oldValue else { return }
            UserDefaults.standard.set(selectedPort, forKey: Self.selectedPortDefaultsKey)
        }
    }

    @Published var identity = ""
    @Published var outputEnabled = false

    @Published var programmedVoltage = 0.0
    @Published var programmedCurrent = 0.0
    @Published var voltageLimit = 0.0
    @Published var currentLimit = 0.0

    @Published var measuredVoltage = 0.0
    @Published var measuredCurrent = 0.0
    @Published var measuredPower = 0.0

    @Published var protectionOVP = false
    @Published var protectionOCP = false
    @Published var protectionOTP = false
    @Published var operatingModeCode = 0

    @Published var multimeterFunction = ""
    @Published var multimeterConfiguration = ""
    @Published var multimeterValue: Double?
    @Published var multimeterRawReading: String?
    @Published var multimeterUnit = ""

    @Published var pendingVoltage = "12.000"
    @Published var pendingCurrent = "1.000"
    @Published var pendingVoltageLimit = "32.000"
    @Published var pendingCurrentLimit = "5.200"

    @Published var voltageSliderValue = 12.0
    @Published var currentSliderValue = 1.0
    @Published var voltageLimitSliderValue = 32.0
    @Published var currentLimitSliderValue = 5.2

    @Published var historyWindow: HistoryWindow = .fiveMinutes
    @Published var graphsPaused = false
    @Published var historyOffsetSeconds: Double = 0

    @Published var presets: [AppPreset] = []
    @Published var automationScript: String = "" {
        didSet {
            UserDefaults.standard.set(automationScript, forKey: Self.automationScriptDefaultsKey)
        }
    }
    @Published var automationRunning = false
    @Published var automationStatus = "Ready"
    @Published var languagePreference: AppLanguagePreference = .system {
        didSet {
            UserDefaults.standard.set(languagePreference.rawValue, forKey: Self.languagePreferenceDefaultsKey)
            refreshMultimeterSessionTitles()
        }
    }

    @Published var scpiCommandInput = ""
    @Published var scpiTranscript: [SCPITranscriptEntry] = []

    @Published var lastRefresh: Date?
    @Published var lastError: String?
    @Published var headerBanner: HeaderBanner?
    @Published var isBusy = false
    @Published private(set) var isConnected = false

    @Published var voltageHistory: [HistorySample] = []
    @Published var currentHistory: [HistorySample] = []
    @Published var powerHistory: [HistorySample] = []
    @Published var voltageSetpointHistory: [HistorySample] = []
    @Published var currentSetpointHistory: [HistorySample] = []
    @Published var multimeterHistory: [HistorySample] = []
    @Published var multimeterSessions: [MultimeterSession] = []

    private let device = KiprimSerialDevice()
    private var pollTask: Task<Void, Never>?
    private var bannerTask: Task<Void, Never>?
    private var automationTask: Task<Void, Never>?
    private var liveCommitTasks: [SliderKind: Task<Void, Never>] = [:]
    private var pausedReferenceTimestamp: Date?

    init() {
        presets = Self.loadPresets()
        automationScript = UserDefaults.standard.string(forKey: Self.automationScriptDefaultsKey) ?? Self.defaultAutomationScript
        multimeterSessions = Self.defaultMultimeterSessions()
        if let saved = UserDefaults.standard.string(forKey: Self.languagePreferenceDefaultsKey),
           let preference = AppLanguagePreference(rawValue: saved) {
            languagePreference = preference
        }
        refreshMultimeterSessionTitles()
        automationStatus = t("Prêt", "Ready")
    }

    var currentLanguage: AppLanguage {
        switch languagePreference {
        case .system:
            Self.detectSystemLanguage()
        case .french:
            .french
        case .english:
            .english
        }
    }

    func t(_ french: String, _ english: String) -> String {
        currentLanguage == .french ? french : english
    }

    func languagePreferenceTitle(_ preference: AppLanguagePreference) -> String {
        switch preference {
        case .system:
            t("Système", "System")
        case .french:
            "Français"
        case .english:
            "English"
        }
    }

    var connectionSummary: String {
        isConnected ? t("Connecté sur \(selectedPort)", "Connected to \(selectedPort)") : t("Aucune connexion active", "No active connection")
    }

    var programmedVoltageText: String { format(programmedVoltage, unit: "V") }
    var programmedCurrentText: String { format(programmedCurrent, unit: "A") }
    var voltageLimitText: String { format(voltageLimit, unit: "V") }
    var currentLimitText: String { format(currentLimit, unit: "A") }
    var measuredVoltageText: String { format(measuredVoltage, unit: "V") }
    var measuredCurrentText: String { format(measuredCurrent, unit: "A") }
    var measuredPowerText: String { format(measuredPower, unit: "W") }

    var multimeterValueText: String {
        guard let multimeterValue else { return t("Aucune lecture distante", "No remote reading") }
        return format(multimeterValue, unit: multimeterUnit)
    }

    var multimeterModeTitle: String {
        Self.multimeterTitle(for: multimeterFunction, language: currentLanguage)
    }

    var multimeterCapabilitiesText: String {
        if multimeterValue == nil {
            return t("Le firmware remonte le mode du multimètre, mais pas de lecture distante exploitable pour ce mode.", "Firmware reports the multimeter mode, but no usable remote reading is available for this mode.")
        }
        return t("Mode synchronisé depuis la face avant. Lecture distante active.", "Mode synchronized from the front panel. Remote reading is active.")
    }

    var multimeterRemoteControlText: String {
        t("Le changement de mode depuis l'app n'est pas fiable avec ce firmware FV:V2.0.0.", "Changing mode from the app is not reliable with firmware FV:V2.0.0.")
    }

    var operatingModeText: String {
        switch operatingModeCode {
        case 0: t("Veille", "Standby")
        case 1: "CV"
        case 2: "CC"
        case 3: t("Défaut", "Fault")
        default: t("Mode \(operatingModeCode)", "Mode \(operatingModeCode)")
        }
    }

    var lastRefreshText: String {
        guard let lastRefresh else { return t("Jamais", "Never") }
        return Self.timeFormatter.string(from: lastRefresh)
    }

    var latestHistoryTimestamp: Date? {
        [
            voltageHistory.last?.timestamp,
            currentHistory.last?.timestamp,
            powerHistory.last?.timestamp,
            multimeterHistory.last?.timestamp
        ]
        .compactMap { $0 }
        .max()
    }

    var maxHistoryOffset: Double {
        guard graphsPaused,
              let latest = pausedReferenceTimestamp ?? latestHistoryTimestamp,
              let earliest = [
                voltageHistory.first?.timestamp,
                currentHistory.first?.timestamp,
                powerHistory.first?.timestamp,
                multimeterHistory.first?.timestamp
              ].compactMap({ $0 }).min()
        else { return 0 }

        let total = latest.timeIntervalSince(earliest)
        if let duration = historyWindow.duration {
            return max(0, total - duration)
        }
        return max(0, total)
    }

    var filteredVoltageHistory: [HistorySample] { filterHistory(voltageHistory) }
    var filteredCurrentHistory: [HistorySample] { filterHistory(currentHistory) }
    var filteredPowerHistory: [HistorySample] { filterHistory(powerHistory) }
    var filteredVoltageSetpointHistory: [HistorySample] { filterHistory(voltageSetpointHistory) }
    var filteredCurrentSetpointHistory: [HistorySample] { filterHistory(currentSetpointHistory) }
    var filteredMultimeterHistory: [HistorySample] { filterHistory(multimeterHistory) }
    var multimeterSessionFunctions: [String] { multimeterSessions.map(\.function) }

    func refreshPorts() {
        availablePorts = Self.discoverPorts()
        if availablePorts.contains(selectedPort) { return }

        let storedPort = UserDefaults.standard.string(forKey: Self.selectedPortDefaultsKey)
        if let storedPort, availablePorts.contains(storedPort) {
            selectedPort = storedPort
            return
        }

        if availablePorts.contains(Self.preferredPowerSupplyPort) {
            selectedPort = Self.preferredPowerSupplyPort
            return
        }

        selectedPort = availablePorts.first ?? ""
    }

    func connect() async {
        guard !selectedPort.isEmpty else {
            presentError(t("Aucun port série sélectionné.", "No serial port selected."))
            return
        }

        isBusy = true
        defer { isBusy = false }

        do {
            try await device.open(path: selectedPort)
            identity = try await device.query("*idn?")
            appendTranscript(.info, t("Connexion ouverte sur \(selectedPort)", "Connection opened on \(selectedPort)"))
            appendTranscript(.response, identity)
            isConnected = true
            clearHistories()
            await pollOnce()
            startPolling()
        } catch {
            isConnected = false
            identity = ""
            presentError(error.localizedDescription)
        }
    }

    func disconnect() async {
        pollTask?.cancel()
        pollTask = nil
        await device.close()
        appendTranscript(.info, t("Connexion fermée", "Connection closed"))
        automationTask?.cancel()
        automationTask = nil
        for task in liveCommitTasks.values {
            task.cancel()
        }
        liveCommitTasks.removeAll()
        automationRunning = false
        automationStatus = t("Arrêté", "Stopped")
        isConnected = false
        identity = ""
        outputEnabled = false
        multimeterFunction = ""
        multimeterConfiguration = ""
        multimeterValue = nil
        multimeterUnit = ""
    }

    func pollOnce() async {
        guard isConnected else { return }

        do {
            let state = try await device.readState()
            update(state: state)
        } catch {
            presentError(error.localizedDescription)
        }
    }

    func applyVoltage() async {
        guard isConnected else { return }
        guard let value = Self.parseNumber(pendingVoltage), value >= 0, value <= 30 else {
            presentError(t("La tension doit être comprise entre 0 et 30 V.", "Voltage must be between 0 and 30 V."))
            return
        }

        await performWrite(commandDescription: "voltage \(Self.display(value))") { [self] in
            try await self.device.setVoltage(value)
        }
    }

    func applyCurrent() async {
        guard isConnected else { return }
        guard let value = Self.parseNumber(pendingCurrent), value >= 0, value <= 10 else {
            presentError(t("Le courant doit être compris entre 0 et 10 A.", "Current must be between 0 and 10 A."))
            return
        }

        await performWrite(commandDescription: "current \(Self.display(value))") { [self] in
            try await self.device.setCurrent(value)
        }
    }

    func applyVoltageLimit() async {
        guard isConnected else { return }
        guard let value = Self.parseNumber(pendingVoltageLimit), value >= 0, value <= 61 else {
            presentError(t("La limite de tension doit être comprise entre 0 et 61 V.", "Voltage limit must be between 0 and 61 V."))
            return
        }

        await performWrite(commandDescription: "voltage:limit \(Self.display(value))") { [self] in
            try await self.device.setVoltageLimit(value)
        }
    }

    func applyCurrentLimit() async {
        guard isConnected else { return }
        guard let value = Self.parseNumber(pendingCurrentLimit), value >= 0, value <= 10.1 else {
            presentError(t("La limite de courant doit être comprise entre 0 et 10.1 A.", "Current limit must be between 0 and 10.1 A."))
            return
        }

        await performWrite(commandDescription: "current:limit \(Self.display(value))") { [self] in
            try await self.device.setCurrentLimit(value)
        }
    }

    func setOutput(enabled: Bool) async {
        guard isConnected else { return }

        await performWrite(commandDescription: "output \(enabled ? 1 : 0)") { [self] in
            try await self.device.setOutput(enabled)
        }
    }

    func sliderChanged(kind: SliderKind, value: Double) {
        switch kind {
        case .voltage:
            voltageSliderValue = value
            pendingVoltage = Self.display(value)
        case .current:
            currentSliderValue = value
            pendingCurrent = Self.display(value)
        case .voltageLimit:
            voltageLimitSliderValue = value
            pendingVoltageLimit = Self.display(value)
        case .currentLimit:
            currentLimitSliderValue = value
            pendingCurrentLimit = Self.display(value)
        }
    }

    func sliderCommit(kind: SliderKind) async {
        switch kind {
        case .voltage:
            await applyVoltage()
        case .current:
            await applyCurrent()
        case .voltageLimit:
            await applyVoltageLimit()
        case .currentLimit:
            await applyCurrentLimit()
        }
    }

    func scheduleLiveCommit(kind: SliderKind) {
        liveCommitTasks[kind]?.cancel()
        guard isConnected else { return }

        liveCommitTasks[kind] = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(420))
            guard !Task.isCancelled else { return }
            await self?.commitPendingTextIfNeeded(kind: kind)
        }
    }

    func nudge(kind: SliderKind, delta: Double) async {
        switch kind {
        case .voltage:
            let next = clamp((Self.parseNumber(pendingVoltage) ?? programmedVoltage) + delta, range: 0...30)
            sliderChanged(kind: .voltage, value: next)
            await applyVoltage()
        case .current:
            let next = clamp((Self.parseNumber(pendingCurrent) ?? programmedCurrent) + delta, range: 0...10)
            sliderChanged(kind: .current, value: next)
            await applyCurrent()
        case .voltageLimit:
            let next = clamp((Self.parseNumber(pendingVoltageLimit) ?? voltageLimit) + delta, range: 0...61)
            sliderChanged(kind: .voltageLimit, value: next)
            await applyVoltageLimit()
        case .currentLimit:
            let next = clamp((Self.parseNumber(pendingCurrentLimit) ?? currentLimit) + delta, range: 0...10.1)
            sliderChanged(kind: .currentLimit, value: next)
            await applyCurrentLimit()
        }
    }

    func toggleGraphPause() {
        graphsPaused.toggle()
        if graphsPaused {
            pausedReferenceTimestamp = latestHistoryTimestamp
            historyOffsetSeconds = 0
        } else {
            pausedReferenceTimestamp = nil
            historyOffsetSeconds = 0
        }
    }

    func historyOffsetChanged(_ value: Double) {
        historyOffsetSeconds = min(max(0, value), maxHistoryOffset)
    }

    func capturePreset(id: Int) {
        guard let index = presets.firstIndex(where: { $0.id == id }) else { return }
        presets[index].voltage = programmedVoltage
        presets[index].current = programmedCurrent
        presets[index].voltageLimit = voltageLimit
        presets[index].currentLimit = currentLimit
        persistPresets()
        appendTranscript(.info, t("Preset \(presets[index].name) capturé depuis l'état courant", "Preset \(presets[index].name) captured from current state"))
    }

    func applyPreset(id: Int) async {
        guard isConnected else { return }
        guard let preset = presets.first(where: { $0.id == id }) else { return }

        pendingVoltage = Self.display(preset.voltage)
        pendingCurrent = Self.display(preset.current)
        pendingVoltageLimit = Self.display(preset.voltageLimit)
        pendingCurrentLimit = Self.display(preset.currentLimit)
        voltageSliderValue = preset.voltage
        currentSliderValue = preset.current
        voltageLimitSliderValue = preset.voltageLimit
        currentLimitSliderValue = preset.currentLimit

        await performWrite(commandDescription: "preset \(preset.name)") { [self] in
            try await self.device.setVoltageLimit(preset.voltageLimit)
            try await self.device.setCurrentLimit(preset.currentLimit)
            try await self.device.setVoltage(preset.voltage)
            try await self.device.setCurrent(preset.current)
        }
    }

    func sendSCPICommand() async {
        guard isConnected else { return }
        let command = scpiCommandInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty else { return }

        isBusy = true
        defer { isBusy = false }

        appendTranscript(.command, command)

        do {
            if let response = try await device.sendRaw(command) {
                appendTranscript(.response, response)
            } else {
                appendTranscript(.info, t("Commande envoyée", "Command sent"))
            }
            scpiCommandInput = ""
            let state = try await device.readState()
            update(state: state)
        } catch {
            presentError(error.localizedDescription)
        }
    }

    func exportCSV() {
        let csv = buildCSV()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "kiprim-history-\(Self.fileDateFormatter.string(from: Date())).csv"
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
            appendTranscript(.info, t("CSV exporté vers \(url.path)", "CSV exported to \(url.path)"))
            showBanner(t("CSV exporté", "CSV exported"), style: .info)
        } catch {
            presentError(t("Export CSV impossible: \(error.localizedDescription)", "CSV export failed: \(error.localizedDescription)"))
        }
    }

    func multimeterSession(for function: String) -> MultimeterSession? {
        multimeterSessions.first(where: { $0.function == normalizedMultimeterFunction(function) })
    }

    func filteredMultimeterHistory(for function: String) -> [HistorySample] {
        guard let session = multimeterSession(for: function) else { return [] }
        return filterHistory(session.history)
    }

    func recentMultimeterReadings(for function: String, limit: Int = 12) -> [HistorySample] {
        guard let session = multimeterSession(for: function) else { return [] }
        return Array(session.history.suffix(limit).reversed())
    }

    func recentMultimeterEvents(for function: String, limit: Int = 16) -> [MultimeterEvent] {
        guard let session = multimeterSession(for: function) else { return [] }
        return Array(session.events.suffix(limit).reversed())
    }

    func exportMultimeterCSV(function: String) {
        guard let session = multimeterSession(for: function) else {
            presentError(t("Aucune session multimètre disponible pour ce mode.", "No multimeter session available for this mode."))
            return
        }

        let csv = buildMultimeterCSV(session: session)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "kiprim-multimeter-\(sanitizedFileName(session.function.lowercased()))-\(Self.fileDateFormatter.string(from: Date())).csv"
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
            appendTranscript(.info, t("CSV multimètre exporté vers \(url.path)", "Multimeter CSV exported to \(url.path)"))
            showBanner(t("CSV multimètre exporté", "Multimeter CSV exported"), style: .info)
        } catch {
            presentError(t("Export CSV multimètre impossible: \(error.localizedDescription)", "Multimeter CSV export failed: \(error.localizedDescription)"))
        }
    }

    func startAutomationScript() {
        guard isConnected else {
            presentError(t("Connecte l'alimentation avant de lancer un script.", "Connect the power supply before starting a script."))
            return
        }

        let commands: [AutomationScriptCommand]
        do {
            commands = try parseAutomationScript()
        } catch {
            presentError(error.localizedDescription)
            return
        }

        guard !commands.isEmpty else {
            presentError(t("Le script est vide.", "The script is empty."))
            return
        }

        automationTask?.cancel()
        automationRunning = true
        automationStatus = t("Script lancé", "Script started")
        appendTranscript(.info, t("Automatisation lancée avec \(commands.count) étapes", "Automation started with \(commands.count) steps"))

        automationTask = Task { [weak self] in
            guard let self else { return }

            do {
                for command in commands {
                    try Task.checkCancellation()
                    await MainActor.run {
                        self.automationStatus = self.describe(command)
                    }
                    try await self.executeAutomationCommand(command)
                }

                await MainActor.run {
                    self.automationRunning = false
                    self.automationStatus = self.t("Terminé", "Completed")
                    self.showBanner(self.t("Script terminé", "Script completed"), style: .info)
                    self.automationTask = nil
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.automationRunning = false
                    self.automationStatus = self.t("Arrêté", "Stopped")
                    self.appendTranscript(.info, self.t("Automatisation annulée", "Automation cancelled"))
                    self.automationTask = nil
                }
            } catch {
                await MainActor.run {
                    self.automationRunning = false
                    self.automationStatus = self.t("Erreur", "Error")
                    self.presentError(error.localizedDescription)
                    self.automationTask = nil
                }
            }
        }
    }

    func stopAutomationScript() {
        automationTask?.cancel()
        automationTask = nil
        automationRunning = false
        automationStatus = t("Arrêté", "Stopped")
    }

    private func performWrite(commandDescription: String, operation: @escaping @Sendable () async throws -> Void) async {
        isBusy = true
        defer { isBusy = false }

        appendTranscript(.command, commandDescription)

        do {
            try await operation()
            appendTranscript(.info, t("Commande appliquée", "Command applied"))
            let state = try await device.readState()
            update(state: state)
        } catch {
            presentError(error.localizedDescription)
        }
    }

    private func commitPendingTextIfNeeded(kind: SliderKind) async {
        guard isConnected, !isBusy else { return }

        switch kind {
        case .voltage:
            guard let value = Self.parseNumber(pendingVoltage),
                  value >= 0, value <= 30,
                  abs(value - programmedVoltage) > 0.0005 else { return }
            await applyVoltage()
        case .current:
            guard let value = Self.parseNumber(pendingCurrent),
                  value >= 0, value <= 10,
                  abs(value - programmedCurrent) > 0.0005 else { return }
            await applyCurrent()
        case .voltageLimit:
            guard let value = Self.parseNumber(pendingVoltageLimit),
                  value >= 0, value <= 61,
                  abs(value - voltageLimit) > 0.0005 else { return }
            await applyVoltageLimit()
        case .currentLimit:
            guard let value = Self.parseNumber(pendingCurrentLimit),
                  value >= 0, value <= 10.1,
                  abs(value - currentLimit) > 0.0005 else { return }
            await applyCurrentLimit()
        }
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1500))
                guard let self else { return }
                await self.pollOnce()
            }
        }
    }

    private func update(state: KiprimDeviceState) {
        let sampleTime = Date()

        outputEnabled = state.outputEnabled
        programmedVoltage = state.programmedVoltage
        programmedCurrent = state.programmedCurrent
        voltageLimit = state.voltageLimit
        currentLimit = state.currentLimit
        measuredVoltage = state.measuredVoltage
        measuredCurrent = state.measuredCurrent
        measuredPower = state.measuredPower
        protectionOVP = state.protectionOVP
        protectionOCP = state.protectionOCP
        protectionOTP = state.protectionOTP
        operatingModeCode = state.operatingModeCode
        multimeterFunction = state.multimeterFunction
        multimeterConfiguration = state.multimeterConfiguration
        multimeterValue = state.multimeterValue
        multimeterRawReading = state.multimeterRawReading
        multimeterUnit = state.multimeterUnit

        pendingVoltage = Self.display(state.programmedVoltage)
        pendingCurrent = Self.display(state.programmedCurrent)
        pendingVoltageLimit = Self.display(state.voltageLimit)
        pendingCurrentLimit = Self.display(state.currentLimit)
        voltageSliderValue = state.programmedVoltage
        currentSliderValue = state.programmedCurrent
        voltageLimitSliderValue = state.voltageLimit
        currentLimitSliderValue = state.currentLimit
        lastRefresh = sampleTime

        append(value: state.measuredVoltage, to: &voltageHistory, at: sampleTime)
        append(value: state.measuredCurrent, to: &currentHistory, at: sampleTime)
        append(value: state.measuredPower, to: &powerHistory, at: sampleTime)
        append(value: state.programmedVoltage, to: &voltageSetpointHistory, at: sampleTime)
        append(value: state.programmedCurrent, to: &currentSetpointHistory, at: sampleTime)
        if let multimeterValue = state.multimeterValue {
            append(value: multimeterValue, to: &multimeterHistory, at: sampleTime)
        }
        updateMultimeterSession(
            function: state.multimeterFunction,
            configuration: state.multimeterConfiguration,
            unit: state.multimeterUnit,
            value: state.multimeterValue,
            rawReading: state.multimeterRawReading,
            timestamp: sampleTime
        )

        if graphsPaused {
            historyOffsetSeconds = min(historyOffsetSeconds, maxHistoryOffset)
        }
    }

    private func filterHistory(_ history: [HistorySample]) -> [HistorySample] {
        guard let latest = pausedReferenceTimestamp ?? latestHistoryTimestamp else { return history }
        let end = latest.addingTimeInterval(-historyOffsetSeconds)

        if let duration = historyWindow.duration {
            let start = end.addingTimeInterval(-duration)
            return history.filter { $0.timestamp >= start && $0.timestamp <= end }
        }

        return history.filter { $0.timestamp <= end }
    }

    private func appendTranscript(_ direction: SCPITranscriptEntry.Direction, _ text: String) {
        scpiTranscript.append(SCPITranscriptEntry(timestamp: Date(), direction: direction, text: text))
        if scpiTranscript.count > Self.maxTranscriptEntries {
            scpiTranscript.removeFirst(scpiTranscript.count - Self.maxTranscriptEntries)
        }
    }

    private func presentError(_ message: String) {
        lastError = message
        showBanner(message, style: .error)
        appendTranscript(.info, "\(t("Erreur", "Error")): \(message)")
    }

    func dismissBanner() {
        bannerTask?.cancel()
        bannerTask = nil
        headerBanner = nil
    }

    private func showBanner(_ message: String, style: HeaderBanner.Style) {
        bannerTask?.cancel()
        headerBanner = HeaderBanner(style: style, message: message)
        bannerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self?.headerBanner = nil
                self?.bannerTask = nil
            }
        }
    }

    private func format(_ value: Double, unit: String) -> String {
        let rendered = Self.valueFormatter.string(from: NSNumber(value: value)) ?? "0.000"
        return unit.isEmpty ? rendered : "\(rendered) \(unit)"
    }

    private func append(value: Double, to history: inout [HistorySample], at timestamp: Date) {
        history.append(HistorySample(timestamp: timestamp, value: value))
        if history.count > Self.maxHistorySamples {
            history.removeFirst(history.count - Self.maxHistorySamples)
        }
    }

    private func buildCSV() -> String {
        let timestamps = Array(
            Set(
                voltageHistory.map(\.timestamp) +
                currentHistory.map(\.timestamp) +
                powerHistory.map(\.timestamp) +
                voltageSetpointHistory.map(\.timestamp) +
                currentSetpointHistory.map(\.timestamp) +
                multimeterHistory.map(\.timestamp)
            )
        ).sorted()

        let voltageByTime = Dictionary(uniqueKeysWithValues: voltageHistory.map { ($0.timestamp, $0.value) })
        let currentByTime = Dictionary(uniqueKeysWithValues: currentHistory.map { ($0.timestamp, $0.value) })
        let powerByTime = Dictionary(uniqueKeysWithValues: powerHistory.map { ($0.timestamp, $0.value) })
        let voltageSetByTime = Dictionary(uniqueKeysWithValues: voltageSetpointHistory.map { ($0.timestamp, $0.value) })
        let currentSetByTime = Dictionary(uniqueKeysWithValues: currentSetpointHistory.map { ($0.timestamp, $0.value) })
        let multimeterByTime = Dictionary(uniqueKeysWithValues: multimeterHistory.map { ($0.timestamp, $0.value) })

        var rows = ["timestamp,voltage_measured_v,voltage_set_v,current_measured_a,current_set_a,power_measured_w,multimeter_value,multimeter_function,output_enabled,mode,ovp,ocp,otp"]

        for timestamp in timestamps {
            rows.append([
                Self.csvDateFormatter.string(from: timestamp),
                csvValue(voltageByTime[timestamp]),
                csvValue(voltageSetByTime[timestamp]),
                csvValue(currentByTime[timestamp]),
                csvValue(currentSetByTime[timestamp]),
                csvValue(powerByTime[timestamp]),
                csvValue(multimeterByTime[timestamp]),
                multimeterFunction,
                outputEnabled ? "1" : "0",
                operatingModeText,
                protectionOVP ? "1" : "0",
                protectionOCP ? "1" : "0",
                protectionOTP ? "1" : "0"
            ].map(csvEscape).joined(separator: ","))
        }

        return rows.joined(separator: "\n")
    }

    private func buildMultimeterCSV(session: MultimeterSession) -> String {
        var rows = ["timestamp,function,title,unit,configuration,raw_reading,value"]

        for event in session.events {
            rows.append([
                Self.csvDateFormatter.string(from: event.timestamp),
                session.function,
                session.title,
                session.unit,
                session.configuration,
                event.rawText,
                csvValue(event.value)
            ].map(csvEscape).joined(separator: ","))
        }

        return rows.joined(separator: "\n")
    }

    private func parseAutomationScript() throws -> [AutomationScriptCommand] {
        let lines = automationScript.components(separatedBy: .newlines)
        var commands: [AutomationScriptCommand] = []

        for (index, rawLine) in lines.enumerated() {
            let lineNumber = index + 1
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") { continue }

            let parts = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard let keyword = parts.first?.lowercased() else { continue }

            switch keyword {
            case "wait":
                guard parts.count == 2, let seconds = Double(parts[1]), seconds >= 0 else {
                    throw automationError(lineNumber, t("Syntaxe attendue: wait <secondes>", "Expected syntax: wait <seconds>"))
                }
                commands.append(.init(sourceLine: lineNumber, action: .wait(seconds)))
            case "output":
                guard parts.count == 2 else {
                    throw automationError(lineNumber, t("Syntaxe attendue: output on|off", "Expected syntax: output on|off"))
                }
                switch parts[1].lowercased() {
                case "on": commands.append(.init(sourceLine: lineNumber, action: .output(true)))
                case "off": commands.append(.init(sourceLine: lineNumber, action: .output(false)))
                default: throw automationError(lineNumber, t("Valeur output invalide, utilise on ou off", "Invalid output value, use on or off"))
                }
            case "voltage":
                commands.append(.init(sourceLine: lineNumber, action: .voltage(try parseAutomationValue(parts, line: lineNumber, label: "voltage"))))
            case "current":
                commands.append(.init(sourceLine: lineNumber, action: .current(try parseAutomationValue(parts, line: lineNumber, label: "current"))))
            case "ovp", "voltage_limit":
                commands.append(.init(sourceLine: lineNumber, action: .voltageLimit(try parseAutomationValue(parts, line: lineNumber, label: "ovp"))))
            case "ocp", "current_limit":
                commands.append(.init(sourceLine: lineNumber, action: .currentLimit(try parseAutomationValue(parts, line: lineNumber, label: "ocp"))))
            case "preset":
                guard parts.count == 2, let presetId = Int(parts[1]), presets.contains(where: { $0.id == presetId }) else {
                    throw automationError(lineNumber, t("Preset invalide, utilise 1 à \(presets.count)", "Invalid preset, use 1 to \(presets.count)"))
                }
                commands.append(.init(sourceLine: lineNumber, action: .preset(presetId)))
            case "poll":
                commands.append(.init(sourceLine: lineNumber, action: .poll))
            default:
                throw automationError(lineNumber, t("Commande inconnue: \(keyword)", "Unknown command: \(keyword)"))
            }
        }

        return commands
    }

    private func executeAutomationCommand(_ command: AutomationScriptCommand) async throws {
        switch command.action {
        case .wait(let seconds):
            appendTranscript(.info, t("Automatisation wait \(Self.display(seconds)) s", "Automation wait \(Self.display(seconds)) s"))
            try await Task.sleep(for: .seconds(seconds))
        case .output(let enabled):
            await setOutput(enabled: enabled)
        case .voltage(let value):
            pendingVoltage = Self.display(value)
            await applyVoltage()
        case .current(let value):
            pendingCurrent = Self.display(value)
            await applyCurrent()
        case .voltageLimit(let value):
            pendingVoltageLimit = Self.display(value)
            await applyVoltageLimit()
        case .currentLimit(let value):
            pendingCurrentLimit = Self.display(value)
            await applyCurrentLimit()
        case .preset(let id):
            await applyPreset(id: id)
        case .poll:
            await pollOnce()
        }
    }

    private func parseAutomationValue(_ parts: [String], line: Int, label: String) throws -> Double {
        guard parts.count == 2,
              let value = Self.parseNumber(parts[1]) else {
            throw automationError(line, t("Syntaxe attendue: \(label) <valeur>", "Expected syntax: \(label) <value>"))
        }
        return value
    }

    private func automationError(_ line: Int, _ message: String) -> NSError {
        NSError(domain: "KiprimAutomation", code: line, userInfo: [
            NSLocalizedDescriptionKey: t("Script ligne \(line): \(message)", "Script line \(line): \(message)")
        ])
    }

    private func clamp(_ value: Double, range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }

    private func csvValue(_ value: Double?) -> String {
        guard let value else { return "" }
        return Self.display(value)
    }

    private func csvEscape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") {
            return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return value
    }

    private func updateMultimeterSession(function: String, configuration: String, unit: String, value: Double?, rawReading: String?, timestamp: Date) {
        let normalized = normalizedMultimeterFunction(function)
        let title = Self.multimeterTitle(for: normalized, language: currentLanguage)
        let normalizedUnit = unit.isEmpty ? Self.multimeterUnit(for: normalized) : unit
        let rawText = normalizedMultimeterReading(rawReading, configuration: configuration, function: normalized)

        if let index = multimeterSessions.firstIndex(where: { $0.function == normalized }) {
            multimeterSessions[index].title = title
            multimeterSessions[index].configuration = configuration
            multimeterSessions[index].unit = normalizedUnit
            multimeterSessions[index].lastValue = value
            multimeterSessions[index].lastRawReading = rawText
            multimeterSessions[index].lastTimestamp = timestamp
            if let value {
                append(value: value, to: &multimeterSessions[index].history, at: timestamp)
            }
            appendMultimeterEvent(rawText: rawText, value: value, to: &multimeterSessions[index].events, at: timestamp)
        } else {
            var session = MultimeterSession(
                function: normalized,
                title: title,
                configuration: configuration,
                unit: normalizedUnit,
                lastValue: value,
                lastRawReading: rawText,
                lastTimestamp: timestamp,
                history: [],
                events: []
            )
            if let value {
                append(value: value, to: &session.history, at: timestamp)
            }
            appendMultimeterEvent(rawText: rawText, value: value, to: &session.events, at: timestamp)
            multimeterSessions.append(session)
        }

        multimeterSessions.sort { lhs, rhs in
            let l = Self.supportedMultimeterFunctions.firstIndex(of: lhs.function) ?? .max
            let r = Self.supportedMultimeterFunctions.firstIndex(of: rhs.function) ?? .max
            return l < r
        }
    }

    private func appendMultimeterEvent(rawText: String?, value: Double?, to events: inout [MultimeterEvent], at timestamp: Date) {
        let text = rawText ?? (value.map(Self.display) ?? "N/A")

        if let last = events.last,
           last.rawText == text,
           last.value == value {
            return
        }

        events.append(MultimeterEvent(timestamp: timestamp, rawText: text, value: value))
        if events.count > Self.maxHistorySamples {
            events.removeFirst(events.count - Self.maxHistorySamples)
        }
    }

    private func clearHistories() {
        voltageHistory = []
        currentHistory = []
        powerHistory = []
        voltageSetpointHistory = []
        currentSetpointHistory = []
        multimeterHistory = []
        multimeterSessions = Self.defaultMultimeterSessions()
        refreshMultimeterSessionTitles()
    }

    private func refreshMultimeterSessionTitles() {
        multimeterSessions = multimeterSessions.map { session in
            var updated = session
            updated.title = Self.multimeterTitle(for: session.function, language: currentLanguage)
            if updated.unit.isEmpty {
                updated.unit = Self.multimeterUnit(for: session.function)
            }
            return updated
        }
    }

    private func persistPresets() {
        if let data = try? JSONEncoder().encode(presets) {
            UserDefaults.standard.set(data, forKey: Self.presetsDefaultsKey)
        }
    }

    private static func loadPresets() -> [AppPreset] {
        if let data = UserDefaults.standard.data(forKey: presetsDefaultsKey),
           let presets = try? JSONDecoder().decode([AppPreset].self, from: data),
           !presets.isEmpty {
            return presets
        }

        return [
            AppPreset(id: 1, name: "M1", voltage: 5.0, current: 1.0, voltageLimit: 5.5, currentLimit: 1.1),
            AppPreset(id: 2, name: "M2", voltage: 9.0, current: 2.0, voltageLimit: 9.5, currentLimit: 2.2),
            AppPreset(id: 3, name: "M3", voltage: 12.0, current: 2.5, voltageLimit: 12.5, currentLimit: 2.6),
            AppPreset(id: 4, name: "M4", voltage: 24.0, current: 3.0, voltageLimit: 24.5, currentLimit: 3.5)
        ]
    }

    private static func discoverPorts() -> [String] {
        let url = URL(fileURLWithPath: "/dev")
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []

        return entries
            .map(\.lastPathComponent)
            .filter { $0.hasPrefix("cu.usbserial") || $0.hasPrefix("cu.usbmodem") }
            .sorted()
            .map { "/dev/\($0)" }
    }

    private static func parseNumber(_ value: String) -> Double? {
        let normalized = value.replacingOccurrences(of: ",", with: ".")
        return Double(normalized)
    }

    private func normalizedMultimeterFunction(_ function: String) -> String {
        let normalized = function.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return normalized.isEmpty ? "UNKNOWN" : normalized
    }

    private func normalizedMultimeterReading(_ rawReading: String?, configuration: String, function: String) -> String? {
        let candidate = (rawReading?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? rawReading : configuration)?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard var candidate, !candidate.isEmpty else { return nil }

        let prefix = function.uppercased() + " "
        if candidate.uppercased().hasPrefix(prefix) {
            candidate = String(candidate.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return candidate
    }

    private func sanitizedFileName(_ value: String) -> String {
        value
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: " ", with: "-")
    }

    static func display(_ value: Double) -> String {
        valueFormatter.string(from: NSNumber(value: value)) ?? "0.000"
    }

    static func readableMeasurement(_ value: Double, function: String, unit: String) -> String {
        let raw = "\(display(value)) \(unit)".trimmingCharacters(in: .whitespaces)
        guard let friendly = friendlyMeasurement(value, function: function, unit: unit) else {
            return raw
        }
        return "\(raw) (\(friendly))"
    }

    static func friendlyMeasurement(_ value: Double, function: String, unit: String) -> String? {
        switch function.uppercased() {
        case "RES":
            return engineeringFormat(value, unit: "Ohm")
        default:
            return nil
        }
    }

    private static func engineeringFormat(_ value: Double, unit: String) -> String {
        let magnitude = abs(value)
        let scaled: Double
        let prefix: String

        switch magnitude {
        case 1_000_000_000...:
            scaled = value / 1_000_000_000
            prefix = "G"
        case 1_000_000...:
            scaled = value / 1_000_000
            prefix = "M"
        case 1_000...:
            scaled = value / 1_000
            prefix = "k"
        case 1..<1_000:
            scaled = value
            prefix = ""
        case 0.001..<1:
            scaled = value * 1_000
            prefix = "m"
        default:
            scaled = value
            prefix = ""
        }

        return "\(display(scaled)) \(prefix)\(unit)"
    }

    static func multimeterTitle(for function: String) -> String {
        multimeterTitle(for: function, language: .french)
    }

    static func multimeterTitle(for function: String, language: AppLanguage) -> String {
        switch function.uppercased() {
        case "VOLT:DC": language == .french ? "Tension DC" : "DC Voltage"
        case "VOLT:AC": language == .french ? "Tension AC" : "AC Voltage"
        case "CURR:DC": language == .french ? "Courant DC" : "DC Current"
        case "CURR:AC": language == .french ? "Courant AC" : "AC Current"
        case "RES": language == .french ? "Ohmmètre" : "Ohmmeter"
        case "CONT": language == .french ? "Continuité" : "Continuity"
        case "DIOD": language == .french ? "Diode" : "Diode"
        case "CAP": language == .french ? "Capacitance" : "Capacitance"
        case "UNKNOWN": language == .french ? "Mode inconnu" : "Unknown mode"
        default: function
        }
    }

    static func multimeterUnit(for function: String) -> String {
        switch function.uppercased() {
        case "VOLT:DC", "VOLT:AC": "V"
        case "CURR:DC", "CURR:AC": "A"
        case "RES": "Ohm"
        case "CAP": "F"
        case "DIOD": "Vf"
        case "CONT": "Cont"
        default: ""
        }
    }

    static func defaultMultimeterSessions() -> [MultimeterSession] {
        supportedMultimeterFunctions.map {
            MultimeterSession(
                function: $0,
                title: multimeterTitle(for: $0),
                configuration: "",
                unit: multimeterUnit(for: $0),
                lastValue: nil,
                lastRawReading: nil,
                lastTimestamp: nil,
                history: [],
                events: []
            )
        }
    }

    private static let preferredPowerSupplyPort = "/dev/cu.usbserial-31220"
    private static let selectedPortDefaultsKey = "kiprim.selectedSerialPort"
    private static let presetsDefaultsKey = "kiprim.appPresets"
    private static let automationScriptDefaultsKey = "kiprim.automationScript"
    private static let languagePreferenceDefaultsKey = "kiprim.languagePreference"
    private static let maxHistorySamples = 720
    private static let maxTranscriptEntries = 60
    private static let supportedMultimeterFunctions = ["VOLT:DC", "VOLT:AC", "CURR:DC", "CURR:AC", "RES", "CONT", "DIOD", "CAP"]
    private static let defaultAutomationScript = """
# Simple timer script
output on
voltage 5.000
current 1.000
wait 10
voltage 9.000
wait 10
output off
"""

    private static let valueFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.minimumFractionDigits = 3
        formatter.maximumFractionDigits = 3
        formatter.minimumIntegerDigits = 1
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeStyle = .medium
        formatter.dateStyle = .none
        return formatter
    }()

    private static let csvDateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let fileDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return formatter
    }()

    private static func detectSystemLanguage() -> AppLanguage {
        let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
        return preferred.hasPrefix("fr") ? .french : .english
    }

    private func describe(_ command: AutomationScriptCommand) -> String {
        switch command.action {
        case .wait(let seconds): t("Attente \(Self.display(seconds)) s", "Wait \(Self.display(seconds)) s")
        case .output(let enabled): enabled ? t("Sortie ON", "Output ON") : t("Sortie OFF", "Output OFF")
        case .voltage(let value): t("Tension \(Self.display(value)) V", "Voltage \(Self.display(value)) V")
        case .current(let value): t("Courant \(Self.display(value)) A", "Current \(Self.display(value)) A")
        case .voltageLimit(let value): "OVP \(Self.display(value)) V"
        case .currentLimit(let value): "OCP \(Self.display(value)) A"
        case .preset(let id): "Preset M\(id)"
        case .poll: t("Lecture immédiate", "Poll now")
        }
    }
}

enum SliderKind: Hashable {
    case voltage
    case current
    case voltageLimit
    case currentLimit
}
