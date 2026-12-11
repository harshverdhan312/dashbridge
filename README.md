# DashBridge

**Dual-Device Android Vehicle Infotainment System (Motorcycle & Car Cockpit)**  
*Flutter (Dart) • Native Android (Kotlin) • Bluetooth Low Energy GATT • Mappls SDK • Android Telecom & NotificationListener*

**DashBridge** (`com.dashbridge.app`) repurposes an older or spare Android smartphone into a dedicated vehicle-mounted infotainment display wirelessly coordinated by your everyday Android smartphone in your pocket.

Instead of fragile, battery-draining screen mirroring, both phones run the same unified application in one of two runtime roles:
- **Primary Device (Controller):** Stays in your pocket/bag. Handles destination search, notification interception, cellular call detection & execution, Bluetooth HFP headset audio routing, and mobile Wi-Fi hotspot sharing.
- **Secondary Device (Vehicle Display):** Mounts on your motorcycle handlebar or car dashboard. Renders an OLED-friendly dark cockpit UI, runs independent GPS turn-by-turn navigation, displays mirrored alerts, and sends remote call Accept/Decline commands over BLE.

---

## Architecture Overview

```text
+-------------------------------------------------------------------+
|                   PRIMARY DEVICE (Controller)                     |
|  Flutter UI (Riverpod) <---> Kotlin Platform Services             |
|   - Destination Search (Mappls AutoSuggest / OSM Fallback)        |
|   - QR Pairing Scanner (mobile_scanner)                           |
|   - BleGattServerManager (connectedDevice FGS + 5-byte Chunker)   |
|   - SmartNotificationListenerService (MessagingStyle + Filter)    |
|   - TelecomCallController (PhoneStateReceiver + Tier 1/2 Telecom) |
+--------+-------------------------+------------------------+-------+
         |                         |                        |
   [BLE GATT Link]          [Wi-Fi Hotspot]         [Bluetooth HFP]
   JSON + HMAC + ACKs       Map Tiles & ETA         Headset Voice
         |                         |                        |
+--------v------------+            |               +--------v-------+
|  SECONDARY DEVICE   |<-----------+               | Helmet / Car   |
|  (Vehicle Display)  |                            | Audio System   |
|  Flutter UI (Motorcycle / Car Modes + Overlays)  +----------------+
|   - MapplsNativeMapView (AndroidView PlatformView)
|   - NavigationForegroundService (location FGS + GPS + OSRM Fallback)
|   - BleGattClientManager (MAC-safe ServiceData Scan + Backoff Sync)
|   - SQLite Rolling Notification History & Cached Routes
+-------------------------------------------------------------------+
```

### Core Engineering Highlights

1. **Native Kotlin BLE GATT Server & Client (Zero Flutter BLE Plugin Limitations)**
   - Primary hosts `BluetoothGattServer` and `BluetoothLeAdvertiser`; Secondary runs filtered `BluetoothLeScanner` and `BluetoothGatt` (`TRANSPORT_LE`) inside `FOREGROUND_SERVICE_CONNECTED_DEVICE` services.
   - Application-layer 5-byte binary framing (`BleChunker`) splits payloads dynamically to `min(negotiatedMtu - 3, 512)` (Android 14+ enforces MTU 517 and 512-byte attribute limits) with sequential `onNotificationSent` / `onCharacteristicWrite` queuing.
   - JSON protocol envelope signed with **HMAC-SHA256**, 128-entry LRU duplicate `messageId` suppression, `ACK` retry queue, 10s `HEARTBEAT` + 30s watchdog, and `SYNC_REQUEST` / `SYNC_RESPONSE` state healing.

2. **QR Code Pairing & MAC-Rotation-Safe Auto-Reconnect**
   - First-time pairing displays a QR code (`qr_flutter`) on Secondary containing an ephemeral pairing secret; Primary scans it (`mobile_scanner`) and starts advertising.
   - Primary embeds a 4-byte `deviceIdHash` in its BLE Scan Response (`00007A4E-...`) so Secondary identifies and auto-reconnects silently with its persisted `authToken` whenever both Bluetooth radios are on—even after Android rotates random BLE MAC addresses.

3. **Mappls Maps, Search & Traffic-Aware Routing (with OSRM/OSM Fallback)**
   - Uses **Mappls Android SDK BoM `2.0.4`** (`mappls-android-sdk` + `rest-apis`) for India-accurate `MapplsAutoSuggest`, `MapplsPlaceDetail` eLoc resolution, `MapplsDirections` (`RESOURCE_ROUTE_ETA` live traffic ETA), and native `MapView` wrapped as a Flutter `PlatformView`.
   - Includes Primary GPS proximity biasing, SQLite route caching (`cached_routes`), off-route detection, and automatic fallback to Photon/Nominatim + OSRM if Mappls is unavailable.

4. **Notification Mirroring (`NotificationListenerService`)**
   - Captures notifications from user-selected apps (WhatsApp, Telegram, SMS, Instagram, Gmail) with `MessagingStyle` extraction, ongoing/progress/group-summary filtering, 500 ms burst deduplication, and graceful handling of Android 15 sensitive/OTP content redaction.
   - Supports riding privacy mode (hide message body on Secondary banners) and SQLite rolling history.

5. **Call Management & HFP Audio Preservation**
   - Detects incoming calls via `ACTION_PHONE_STATE_CHANGED` + `TelephonyCallback` (`TelecomCallController`) and resolves contact names via `ContactsContract`.
   - Supports **Tier 1** (`TelecomManager.acceptRingingCall()` / `endCall()` with `ANSWER_PHONE_CALLS`) so your default Phone app stays unchanged, plus **Tier 2** (`SmartInCallService` + optional `ROLE_DIALER`) for OEM ROMs that restrict non-default dialers.
   - Call audio remains strictly on Primary -> paired Bluetooth HFP helmet/headset.

6. **Vehicle-Oriented Cockpits**
   - **Motorcycle Mode:** OLED black background, oversized status pills, high-contrast maneuver HUD, >= 56dp gloved touch targets, burn-in pixel shift.
   - **Car Mode:** Responsive portrait/landscape split layout with live Mappls map panel and notification/telemetry rail.

---

## Tech Stack

| Layer | Technology |
|---|---|
| Cross-Platform UI & State | Flutter (`3.44.0`), Dart (`3.12.0`), `flutter_riverpod` (`^3.5.0`) |
| Native Android Integration | Kotlin (`2.3.20`), Android Gradle Plugin (`9.0.1`), `minSdk 26`, `targetSdk 35` |
| BLE Transport | Android `BluetoothGattServer`, `BluetoothGatt`, `BluetoothLeAdvertiser`, `BluetoothLeScanner` |
| Maps, Search & Routing | Mappls SDK BoM `2.0.4` (`mappls-android-sdk`), Photon/Nominatim + OSRM fallback |
| Local Persistence | `sqflite` (`^2.4.6`) + Android `SharedPreferences` |
| QR Pairing | `qr_flutter` (`^4.1.0`), `mobile_scanner` (`^7.5.0`) |
| Notifications & Calls | Android `NotificationListenerService`, `TelecomManager`, `InCallService`, `TelephonyCallback` |

---

## Project Structure

```text
lib/
├── main.dart, app.dart
├── core/
│   ├── constants/          # BLE UUIDs, protocol version & message types
│   ├── enums/              # DeviceRole, DashboardMode, BleConnectionState
│   └── utils/              # HMAC-SHA256 signing, PIN/secret & deviceIdHash helpers
├── data/
│   ├── models/             # CommunicationMessage, DeviceInformation, Navigation*, NotificationData, CallSession, DeviceStatus, ApplicationSettings
│   ├── platform_bridges/   # MethodChannel / EventChannel bridges (BLE, Nav, Notifications, Calls)
│   └── storage/            # sqflite v3 migrations & DAOs (settings, paired_devices, recent_destinations, cached_routes, notifications)
├── domain/
│   ├── bluetooth/          # QrPairingPayload, ReconnectBackoffScheduler
│   ├── navigation/         # Mappls + OSM search & Mappls + OSRM routing services
│   └── protocol/           # ProtocolRouter (envelope validation, HMAC, 128-entry dedup)
├── state/                  # Riverpod Notifiers (BLE, Navigation, Notifications, Calls, Status, Settings)
└── presentation/
    ├── shared/             # RoleSelectionScreen
    ├── primary/            # PrimaryHomeScreen, QrScannerScreen, DestinationSearchScreen, NotificationAppsScreen, CallPermissionsScreen, PrimarySettingsScreen
    └── secondary/          # SecondaryDashboardScreen (Moto/Car), FullNavigationScreen, MapplsNativeMapView, VehicleGlobalOverlays, NotificationHistoryScreen, ConnectionErrorBanner, SecondarySettingsScreen, AboutDiagnosticsScreen

android/app/src/main/kotlin/com/smartconnect/smart_connect/
├── MainActivity.kt
├── ble/                    # BleConstants, BleChunker, BleForegroundService, BleGattServerManager, BleGattClientManager
├── bridge/                 # BleMethodHandler, BlePermissionHelper, NavigationMethodHandler, NotificationMethodHandler, CallMethodHandler
├── connectivity/           # HotspotIntentHelper, NetworkTelemetryMonitor, DeviceTelemetryHelper
├── navigation/             # NavigationForegroundService, MapplsApiHelper, MapplsMapPlatformView
├── notifications/          # SmartNotificationListenerService, NotificationParser, NotificationFilterStore
└── calls/                  # CallPhoneStateReceiver, SmartInCallService, TelecomCallController
```

---

## Setup & Build Instructions

### Prerequisites
- Flutter SDK `3.44+` & Android SDK (`minSdk 26`, `compileSdk 36`)
- Two physical Android smartphones (Android 8.0+ with BLE; Primary must support BLE peripheral advertising)
- A **Mappls Developer Console** app configured for:
  - **Package Name:** `com.dashbridge.app`
  - **Signing Fingerprint:** Your debug/release keystore SHA-1 / SHA-256

### 1. Place Mappls Configuration Files
Download your `<appId>.a.conf` and `<appId>.a.olf` files from the Mappls Console and place them inside:
```text
android/app/<appId>.a.conf
android/app/<appId>.a.olf
```
*(Both patterns are excluded in `.gitignore`.)*

### 2. Install Dependencies & Build APKs
```powershell
flutter pub get
flutter build apk --debug --split-per-abi
```

Install onto connected devices via ADB (`arm64-v8a` for most modern Android phones, `armeabi-v7a` for 32-bit devices):
```powershell
adb install -r build\app\outputs\flutter-apk\app-arm64-v8a-debug.apk
```

> **Android 13+ Note for Sideloaded Notification Access:** If *DashBridge Notification Bridge* is greyed out under **Notification Access**, open **Settings -> Apps -> DashBridge -> ⋮ (top right) -> Allow restricted settings**, then enable Notification Access.

---

## Testing & Verification

Run Dart static analysis, unit/widget tests, and Android Kotlin unit tests:
```powershell
flutter analyze
flutter test
.\android\gradlew.bat -p android testDebugUnitTest
```

Verified suites in this repository:
- **Dart / Flutter (`20` tests):** `test/protocol_router_test.dart`, `test/navigation_services_test.dart`, `test/phase3_4_6_test.dart`, `test/widget_test.dart`
- **Kotlin JUnit:** `BleChunkerTest.kt` (MTU 517 & MTU 23 out-of-order reassembly + stale-buffer pruning) and `NotificationParserTest.kt` (flag filtering + Android 15 sensitive redaction detection)

---

## Architecture & Specification Reference

For the full system design, BLE protocol schema, Android permissions matrix, sequence diagrams, and risk register, see [FEATURE_SPECIFICATION.md](file:///c:/development/smart-connect/FEATURE_SPECIFICATION.md).
