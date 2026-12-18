import 'dart:convert';

import 'package:http/http.dart' as http;

class RouteAgentAction {
  const RouteAgentAction({required this.speech, this.action, this.target});

  final String speech;
  final String? action;
  final String? target;
}

/// Gemini backed route and voice helper with deterministic local intent fallback.
class GeminiRouteAgent {
  GeminiRouteAgent({http.Client? client, String? apiKey})
    : _client = client ?? http.Client(),
      _ownsClient = client == null,
      _apiKey = apiKey ?? const String.fromEnvironment('GEMINI_API_KEY');

  final http.Client _client;
  final bool _ownsClient;
  final String _apiKey;

  Future<RouteAgentAction> respond({
    required String command,
    required String language,
    required Map<String, Object?> context,
    bool online = true,
  }) async {
    if (online && _apiKey.isNotEmpty) {
      try {
        final response = await _client
            .post(
              Uri.parse(
                'https://generativelanguage.googleapis.com/v1beta/'
                'models/gemini-2.0-flash:generateContent?key=$_apiKey',
              ),
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({
                'systemInstruction': {
                  'parts': [
                    {
                      'text':
                          'Return only JSON with speech (1-2 short sentences), action, target. '
                          'Allowed actions: select_condition, select_route, select_hospital, none. '
                          'Use a target from context. Reply in $language.',
                    },
                  ],
                },
                'contents': [
                  {
                    'role': 'user',
                    'parts': [
                      {
                        'text': jsonEncode({'command': command, ...context}),
                      },
                    ],
                  },
                ],
                'generationConfig': {'responseMimeType': 'application/json'},
              }),
            )
            .timeout(const Duration(seconds: 5));
        if (response.statusCode == 200) {
          final body = jsonDecode(response.body) as Map<String, dynamic>;
          final candidates = body['candidates'] as List?;
          final content = candidates?.firstOrNull?['content'] as Map?;
          final parts = content?['parts'] as List?;
          final payload = parts?.firstOrNull as Map?;
          final decoded = jsonDecode('${payload?['text'] ?? '{}'}') as Map;
          return RouteAgentAction(
            speech:
                '${decoded['speech'] ?? 'I could not determine that request.'}',
            action: decoded['action']?.toString(),
            target: decoded['target']?.toString(),
          );
        }
      } on Object {
        // Network and service errors use the local command matcher below.
      }
    }
    final text = command.toLowerCase();
    const conditions = <String, List<String>>{
      'cardiac': ['heart attack', 'cardiac', 'chest pain'],
      'stroke': ['stroke'],
      'trauma': ['accident', 'trauma'],
      'respiratory': ['breathing', 'respiratory', 'low oxygen'],
      'bleeding': ['bleeding'],
      'burns': ['burn'],
      'pregnancy': ['pregnancy', 'delivery', 'childbirth'],
      'other': ['other emergency', 'unknown emergency'],
    };
    for (final entry in conditions.entries) {
      if (entry.value.any(text.contains)) {
        return RouteAgentAction(
          speech: 'Selecting ${entry.key} emergency care.',
          action: 'select_condition',
          target: entry.key,
        );
      }
    }
    if (text.contains('fastest') || text.contains('shortest')) {
      return const RouteAgentAction(
        speech: 'Selecting the fastest available route.',
        action: 'select_route',
        target: 'fastest',
      );
    }
    return const RouteAgentAction(
      speech: 'I did not recognize that request. Say fastest route or a hospital name.',
    );
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }
}
