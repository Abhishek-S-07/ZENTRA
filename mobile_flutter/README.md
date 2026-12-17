# PranaDrive

PranaDrive is a standalone Flutter app for ambulance drivers. It gets driving
route estimates from the free OSRM services and shows them on OpenStreetMap.
No custom server or map API key is required. Bed, oxygen, and blood availability
are hospital-side information and remain unknown until entered in the Hospital
Desk Status panel. Demo values are clearly labeled and require an explicit
action.

The Ready and Patient screens can connect to an ESP32 named `PranaDrive-A1`
over Bluetooth on Android. The sensor sends vital readings and the app can
send a buzzer command back to it. Bluetooth is not available in the Chrome
preview; use an Android phone and grant the requested permissions.

## Run

```shell
flutter run -d chrome
```

The app falls back to Anna University, Guindy when device location is unavailable.
If route services or the internet are unavailable, it shows a retry message
without drawing sample routes. Connect the ESP32 and grant Bluetooth
permissions from the `Sensor: Off` control on the Ready or Patient screen. The
hospital demo-status button is inside the Hospital Status panel on the Drive
to Hospital screen.

## Validate

```shell
flutter analyze
flutter test
```
