# PranaDrive

PranaDrive is a standalone Flutter app designed for ambulance drivers. It
provides a simple, multilingual workflow for patient intake, hospital route
selection, and arrival confirmation.

## Features

- Driver sign-in using an ambulance number and a registered driver name.
- English, Tamil, Telugu, Malayalam, and Kannada interface and voice prompts.
- OpenStreetMap display with OSRM driving-route estimates to Chennai hospitals.
- Hospital bed, oxygen, and blood readiness entered through a clearly labeled
  manual/demo panel.
- Optional ESP32 sensor connection over Bluetooth Low Energy. The app scans
  nearby devices and asks the driver to select the exact device before
  connecting.
- Separate ESP32 connection and MAX30102/MAX30105 sensor hardware status.
- Patient heart-rate and oxygen readings, with sensor and patient selections
  retained during workflow navigation.

## Routing and hospital information

Route estimates come from public OSRM services and are displayed on
OpenStreetMap tiles. They are estimates, not real-time traffic information.
The app requires an internet connection for map tiles and route requests, but
does not require a Google Maps API key or a custom backend.

Hospital bed, oxygen, and blood readiness are not provided by the route
service. They remain unknown until entered in the Hospital Desk Status panel.
Demo readiness values are labeled and only applied after an explicit action.

## Run

From the Flutter project folder:

```shell
cd mobile_flutter
flutter pub get
flutter run -d chrome
```

For Bluetooth sensor use, run on a supported Android phone, grant the requested
Bluetooth permissions, tap the sensor control, and select the intended device
from the nearby-device list.

## Validate

```shell
cd mobile_flutter
flutter analyze
flutter test
```
