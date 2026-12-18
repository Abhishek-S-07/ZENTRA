import 'package:material_ui/material_ui.dart';
import 'package:mobile_flutter/pranadrive/pranadrive_app.dart';
import 'pranacare/pranacare_theme.dart';
import 'pranacare/screens/login_screen.dart';
import 'pranacare/screens/patient_card_screen.dart';
import 'pranacare/screens/pranacare_shell.dart';
import 'pranacare/state/pranacare_controller.dart';

void main() {
  const launchPranaDrive = bool.fromEnvironment('PRANADRIVE_APP');
  runApp(
    launchPranaDrive ? const PranaDriveApp() : const PranaCareApp(),
  );
}

/// Root widget launching the PranaCare patient & blood donor application.
class PranaCareApp extends StatefulWidget {
  const PranaCareApp({super.key});

  @override
  State<PranaCareApp> createState() => _PranaCareAppState();
}

class _PranaCareAppState extends State<PranaCareApp> {
  final PranaCareController _controller = PranaCareController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return MaterialApp(
          title: 'PranaCare',
          debugShowCheckedModeBanner: false,
          theme: PranaCareTheme.buildTheme(),
          onGenerateRoute: (settings) {
            final name = settings.name ?? '';
            if (name.contains('/patient-card/')) {
              return MaterialPageRoute<void>(
                settings: settings,
                builder: (_) => PatientCardScreen(
                  controller: _controller,
                  rawPayload: name,
                ),
              );
            }
            return null;
          },
          home: _controller.isLoggedIn
              ? PranaCareShell(controller: _controller)
              : LoginScreen(controller: _controller),
        );
      },
    );
  }
}
