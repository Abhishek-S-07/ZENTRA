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
Successful hospital lists, readiness values, route corridors, and maneuver
guidance are saved locally. If route services are unavailable, a saved route is
shown with an Offline Rural Cache status only when its saved origin is within
500 m of the current location; the app does not invent or reuse a distant
route. `flutter_map` persistently caches tiles that have been
viewed, subject to the tile source's cache headers. This does not pre-download
an entire route corridor; deployments requiring guaranteed offline map coverage
must use a tile source licensed for offline use and provision its tiles.

The Drive to Hospital map stays in-app and offers Street/Satellite and Traffic
controls. Satellite imagery comes from Esri. The current map sources do not
provide live traffic data, so the Traffic control reports that limitation
rather than displaying simulated traffic. The fixed header provides screen
readout, voice commands in the selected language, voice selection, and End
Shift. Speech commands are matched locally to the current screen options.

Connect the ESP32 and grant Bluetooth permissions from the `Sensor: Off`
control on the Ready or Patient screen. The hospital demo-status button is
inside the Hospital Status panel on the Drive to Hospital screen.

## Validate

```shell
flutter analyze
flutter test
```
