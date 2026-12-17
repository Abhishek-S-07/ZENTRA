import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

Future<bool> openGoogleMaps(double lat, double lng, String hospitalName) async {
  final navigationUri = Uri.parse('google.navigation:q=$lat,$lng&mode=d');
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      if (await launchUrl(
        navigationUri,
        mode: LaunchMode.externalApplication,
      )) {
        return true;
      }
    } on PlatformException {
      // Use the browser route if the navigation scheme is unavailable.
    }
  }

  final fallbackUri = Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    'destination': '$lat,$lng',
    'travelmode': 'driving',
    'destination_name': hospitalName,
  });
  return launchUrl(fallbackUri, mode: LaunchMode.externalApplication);
}
