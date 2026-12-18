# ZENTRA mobile Flutter app

The default launch remains PranaCare. Launch the ambulance-driver app with:

```sh
flutter run --dart-define=PRANADRIVE_APP=true
```

PranaDrive’s BLE scanner connects to `PranaDrive-A1` and stores its recognized
Bluetooth remote ID locally so it can still identify the sensor when its
advertised name is temporarily missing.

## Validation

```sh
flutter analyze
flutter test
```
