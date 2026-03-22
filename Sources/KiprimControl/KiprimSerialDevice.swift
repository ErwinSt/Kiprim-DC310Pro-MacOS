import Foundation
import Darwin

struct KiprimDeviceState: Sendable {
    let outputEnabled: Bool
    let programmedVoltage: Double
    let programmedCurrent: Double
    let voltageLimit: Double
    let currentLimit: Double
    let measuredVoltage: Double
    let measuredCurrent: Double
    let measuredPower: Double
    let protectionOVP: Bool
    let protectionOCP: Bool
    let protectionOTP: Bool
    let operatingModeCode: Int
    let multimeterFunction: String
    let multimeterConfiguration: String
    let multimeterValue: Double?
    let multimeterRawReading: String?
    let multimeterUnit: String
}

private struct MultimeterReadback {
    let value: Double?
    let rawText: String?
}

enum KiprimSerialError: LocalizedError {
    case openFailed(String)
    case configureFailed(String)
    case notConnected
    case writeFailed(String)
    case timeout
    case invalidResponse(String)

    var errorDescription: String? {
        let french = (Locale.preferredLanguages.first?.lowercased() ?? "en").hasPrefix("fr")
        switch self {
        case let .openFailed(message):
            return french ? "Impossible d'ouvrir le port série: \(message)" : "Unable to open serial port: \(message)"
        case let .configureFailed(message):
            return french ? "Impossible de configurer le port série: \(message)" : "Unable to configure serial port: \(message)"
        case .notConnected:
            return french ? "Aucun périphérique série connecté." : "No serial device connected."
        case let .writeFailed(message):
            return french ? "Échec d'envoi de la commande: \(message)" : "Failed to send command: \(message)"
        case .timeout:
            return french ? "Temps d'attente dépassé pendant la lecture de la réponse." : "Timed out while waiting for the response."
        case let .invalidResponse(message):
            return french ? "Réponse inattendue du périphérique: \(message)" : "Unexpected device response: \(message)"
        }
    }
}

actor KiprimSerialDevice {
    private var fileDescriptor: Int32 = -1

    deinit {
        if fileDescriptor >= 0 {
            Darwin.close(fileDescriptor)
        }
    }

    func open(path: String) throws {
        if fileDescriptor >= 0 {
            Darwin.close(fileDescriptor)
            fileDescriptor = -1
        }

        let descriptor = Darwin.open(path, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard descriptor >= 0 else {
            throw KiprimSerialError.openFailed(String(cString: strerror(errno)))
        }

        do {
            try configure(descriptor)
            fileDescriptor = descriptor
        } catch {
            Darwin.close(descriptor)
            throw error
        }
    }

    func close() {
        guard fileDescriptor >= 0 else { return }
        Darwin.close(fileDescriptor)
        fileDescriptor = -1
    }

    func query(_ command: String) async throws -> String {
        let response = try await send(command: command, expectResponse: true)
        return response
    }

    func sendRaw(_ command: String) async throws -> String? {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return nil }
        let expectsResponse = trimmed.contains("?")
        let response = try await send(command: trimmed, expectResponse: expectsResponse)
        return expectsResponse ? response : nil
    }

    func setVoltage(_ value: Double) async throws {
        _ = try await send(command: String(format: "voltage %.3f", value), expectResponse: false)
    }

    func setCurrent(_ value: Double) async throws {
        _ = try await send(command: String(format: "current %.3f", value), expectResponse: false)
    }

    func setVoltageLimit(_ value: Double) async throws {
        _ = try await send(command: String(format: "voltage:limit %.3f", value), expectResponse: false)
    }

    func setCurrentLimit(_ value: Double) async throws {
        _ = try await send(command: String(format: "current:limit %.3f", value), expectResponse: false)
    }

    func setOutput(_ enabled: Bool) async throws {
        _ = try await send(command: "output \(enabled ? 1 : 0)", expectResponse: false)
    }

    func readState() async throws -> KiprimDeviceState {
        let allInfo = try await query("measure:all:info?")
        let parsedAllInfo = try Self.parseAllInfo(from: allInfo)
        let parsedOutput = try await query("output?")
        let parsedVoltage = try Self.parseDouble(from: await query("voltage?"))
        let parsedCurrent = try Self.parseDouble(from: await query("current?"))
        let parsedVoltageLimit = try Self.parseDouble(from: await query("voltage:limit?"))
        let parsedCurrentLimit = try Self.parseDouble(from: await query("current:limit?"))
        let parsedMeasuredVoltage = parsedAllInfo.voltage
        let parsedMeasuredCurrent = parsedAllInfo.current
        let parsedMeasuredPower = parsedAllInfo.power
        let multimeterFunction = try await query("function?")
        let multimeterConfiguration = try await query("configure?")
        let multimeterReadback = try await readMultimeterReadback(for: multimeterFunction, configuration: multimeterConfiguration)
        let multimeterUnit = Self.unit(for: multimeterFunction)

        return KiprimDeviceState(
            outputEnabled: parsedOutput.uppercased() == "ON",
            programmedVoltage: parsedVoltage,
            programmedCurrent: parsedCurrent,
            voltageLimit: parsedVoltageLimit,
            currentLimit: parsedCurrentLimit,
            measuredVoltage: parsedMeasuredVoltage,
            measuredCurrent: parsedMeasuredCurrent,
            measuredPower: parsedMeasuredPower,
            protectionOVP: parsedAllInfo.ovp,
            protectionOCP: parsedAllInfo.ocp,
            protectionOTP: parsedAllInfo.otp,
            operatingModeCode: parsedAllInfo.modeCode,
            multimeterFunction: multimeterFunction,
            multimeterConfiguration: multimeterConfiguration,
            multimeterValue: multimeterReadback.value,
            multimeterRawReading: multimeterReadback.rawText,
            multimeterUnit: multimeterUnit
        )
    }

    private func send(command: String, expectResponse: Bool) async throws -> String {
        guard fileDescriptor >= 0 else {
            throw KiprimSerialError.notConnected
        }

        tcflush(fileDescriptor, TCIOFLUSH)

        let payload = Array("\(command)\n".utf8)
        let written = payload.withUnsafeBytes { bytes in
            Darwin.write(fileDescriptor, bytes.baseAddress, bytes.count)
        }

        guard written == payload.count else {
            throw KiprimSerialError.writeFailed(String(cString: strerror(errno)))
        }

        guard expectResponse else {
            return ""
        }

        let deadline = Date().addingTimeInterval(1.0)
        var buffer = [UInt8](repeating: 0, count: 256)
        var response = Data()

        while Date() < deadline {
            let count = Darwin.read(fileDescriptor, &buffer, buffer.count)
            if count > 0 {
                response.append(buffer, count: count)
                if response.suffix(2) == Data([0x0d, 0x0a]) {
                    let line = String(decoding: response, as: UTF8.self)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !line.isEmpty {
                        return line
                    }
                }
            } else if count == -1 && errno != EAGAIN {
                throw KiprimSerialError.invalidResponse(String(cString: strerror(errno)))
            }

            try await Task.sleep(for: .milliseconds(20))
        }

        throw KiprimSerialError.timeout
    }

    private func readMultimeterReadback(for function: String, configuration: String) async throws -> MultimeterReadback {
        let normalized = function.uppercased()
        let commands: [String]

        switch normalized {
        case "VOLT:DC":
            commands = ["measure:voltage:dc?", "meas:volt?"]
        case "VOLT:AC":
            commands = ["measure:voltage:ac?"]
        case "CURR:DC":
            commands = ["measure:current:dc?", "meas:curr?"]
        case "CURR:AC":
            commands = ["measure:current:ac?"]
        case "RES":
            commands = ["measure:resistance?", "measure:res?"]
        case "CONT":
            commands = ["measure:continuity?"]
        case "DIOD":
            commands = ["measure:diode?"]
        case "CAP":
            commands = ["measure:capacitance?", "measure:cap?"]
        default:
            commands = []
        }

        for command in commands {
            let response = try await query(command)
            if response == "ERR" {
                continue
            }
            let parsed = Self.parseMultimeterResponse(response, function: normalized)
            if parsed.value != nil || parsed.rawText != nil {
                return parsed
            }
        }

        return Self.parseMultimeterResponse(configuration, function: normalized)
    }

    private func configure(_ descriptor: Int32) throws {
        var options = termios()
        guard tcgetattr(descriptor, &options) == 0 else {
            throw KiprimSerialError.configureFailed(String(cString: strerror(errno)))
        }

        cfmakeraw(&options)
        options.c_cflag |= tcflag_t(CLOCAL | CREAD)
        options.c_cflag &= ~tcflag_t(PARENB)
        options.c_cflag &= ~tcflag_t(CSTOPB)
        options.c_cflag &= ~tcflag_t(CSIZE)
        options.c_cflag |= tcflag_t(CS8)
        options.c_cc.16 = 0
        options.c_cc.17 = 0

        guard cfsetispeed(&options, speed_t(B115200)) == 0 else {
            throw KiprimSerialError.configureFailed(String(cString: strerror(errno)))
        }

        guard cfsetospeed(&options, speed_t(B115200)) == 0 else {
            throw KiprimSerialError.configureFailed(String(cString: strerror(errno)))
        }

        guard tcsetattr(descriptor, TCSANOW, &options) == 0 else {
            throw KiprimSerialError.configureFailed(String(cString: strerror(errno)))
        }
    }

    private static func parseDouble(from response: String) throws -> Double {
        guard let value = Double(response.replacingOccurrences(of: ",", with: ".")) else {
            throw KiprimSerialError.invalidResponse(response)
        }
        return value
    }

    private static func parseAllInfo(from response: String) throws -> (voltage: Double, current: Double, power: Double, ovp: Bool, ocp: Bool, otp: Bool, modeCode: Int) {
        let parts = response
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        guard parts.count >= 7,
              let voltage = Double(parts[0]),
              let current = Double(parts[1]),
              let power = Double(parts[2]),
              let modeCode = Int(parts[6]) else {
            throw KiprimSerialError.invalidResponse(response)
        }

        return (
            voltage,
            current,
            power,
            Self.bool(from: parts[3]),
            Self.bool(from: parts[4]),
            Self.bool(from: parts[5]),
            modeCode
        )
    }

    private static func bool(from value: String) -> Bool {
        switch value.uppercased() {
        case "1", "ON", "TRUE":
            true
        default:
            false
        }
    }

    private static func unit(for function: String) -> String {
        switch function.uppercased() {
        case "VOLT:DC", "VOLT:AC":
            return "V"
        case "CURR:DC", "CURR:AC":
            return "A"
        case "RES":
            return "Ohm"
        case "CAP":
            return "F"
        case "DIOD":
            return "Vf"
        case "CONT":
            return "Cont"
        default:
            return ""
        }
    }

    private static func parseMultimeterResponse(_ response: String, function: String) -> MultimeterReadback {
        let trimmed = response.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "ERR" else {
            return MultimeterReadback(value: nil, rawText: nil)
        }

        let cleaned = cleanedMultimeterText(trimmed, function: function)

        if cleaned.uppercased().contains("OL") {
            return MultimeterReadback(value: nil, rawText: cleaned)
        }

        if let value = parseFirstNumber(from: cleaned) {
            return MultimeterReadback(value: value, rawText: cleaned)
        }

        return MultimeterReadback(value: nil, rawText: cleaned)
    }

    private static func cleanedMultimeterText(_ text: String, function: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let upperFunction = function.uppercased()
        let upperText = trimmed.uppercased()

        if upperText.hasPrefix(upperFunction + " ") {
            return String(trimmed.dropFirst(function.count + 1)).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return trimmed
    }

    private static func parseFirstNumber(from text: String) -> Double? {
        let pattern = #"[-+]?\d*\.?\d+(?:[Ee][-+]?\d+)?"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range, in: text) else {
            return nil
        }

        return Double(text[range].replacingOccurrences(of: ",", with: "."))
    }
}
