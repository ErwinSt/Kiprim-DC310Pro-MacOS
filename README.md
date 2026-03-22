# Kiprim DC310Pro macOS Control App

![KiprimControl screenshot](./screenshot.jpeg)

Native macOS app in SwiftUI to control a `KIPRIM DC310Pro` bench power supply and monitor its integrated multimeter over USB serial.

This project was built and tested against a real `DC310Pro` on macOS using the rear USB device port and the serial protocol exposed by the instrument.

## Highlights

- Native macOS UI in `SwiftUI`
- Dual UI language: French / English
- Automatic language selection from macOS, with manual override inside the app
- USB serial communication at `115200 8N1`
- Automatic serial port discovery with preferred-port selection
- Real-time control of:
  - output voltage
  - current limit
  - output ON/OFF
  - OVP / OCP limits
- Live laboratory-style charts for:
  - output voltage
  - output current
  - output power
- Multimeter session view with dedicated tabs for:
  - DC voltage
  - AC voltage
  - DC current
  - AC current
  - resistance
  - continuity
  - diode
  - capacitance
- Per-mode multimeter session history with CSV export
- Software presets `M1-M4`
- SCPI console for manual commands
- Local automation scripts with timers
- Non-blocking in-app status banners

## Device Notes

The DC310Pro uses a serial USB connection, not SSH.

Confirmed working on this hardware/firmware:

- Device: `KIPRIM DC310Pro`
- Example identification: `KIPRIM,DC310Pro,...,FV:V2.0.0`
- Serial settings: `115200 8N1`

Typical macOS device path seen during development:

```text
/dev/cu.usbserial-31220
```

## What The App Can Do

### Power Supply

- Read identification with `*idn?`
- Poll output state and measurements
- Set voltage and current
- Toggle output ON/OFF
- Adjust OVP / OCP
- Display real-time charts
- Export lab history to CSV

### Multimeter

- Track the currently active front-panel measurement mode automatically
- Keep a separate session history per measurement function
- Show both raw and human-friendly values for resistance readings
- Preserve non-numeric states such as `OL`
- Export each multimeter mode session to CSV

### Automation

The app includes a local timer-based script runner for repeatable bench tasks.

Supported script commands:

```text
wait <seconds>
output on|off
voltage <value>
current <value>
ovp <value>
ocp <value>
preset <1-4>
poll
```

Example:

```text
output on
voltage 5.000
current 1.000
wait 10
voltage 9.000
wait 10
output off
```

## Build And Run

Requirements:

- macOS
- Xcode command line tools
- Swift toolchain with SwiftUI and Charts support

Build:

```bash
swift build
```

Run:

```bash
swift run
```

Create a release `.app`, zip it, and install it into `Applications`:

```bash
./scripts/package_app.sh
```

The script will:

- build the app in release mode
- generate `dist/KiprimControl.app`
- generate `dist/KiprimControl.app.zip`
- install the app into `/Applications` when possible, otherwise `~/Applications`

## Project Structure

```text
Package.swift
Sources/KiprimControl/KiprimControlApp.swift
Sources/KiprimControl/AppModel.swift
Sources/KiprimControl/KiprimSerialDevice.swift
```

## Known Limitations

- Multimeter mode switching from the app is not reliable on the tested firmware, so mode selection is expected to be done from the front panel.
- Hardware preset-bank control is not properly exposed by the tested firmware over SCPI, so the app uses software presets instead.
- Some multimeter functions may expose partial or inconsistent remote readback depending on firmware behavior.

## Safety

This app can change live power supply settings.

- Verify voltage/current limits before enabling output.
- Treat automation scripts as live bench control.
- Confirm OVP/OCP settings match your DUT before applying power.

## License

No license file has been added yet. If you plan to publish the project publicly, add one explicitly.
