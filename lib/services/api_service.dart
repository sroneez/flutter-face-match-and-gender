import 'package:http/http.dart' as http;
import 'dart:convert';

class ApiService {
  // ─── CONFIGURATION ────────────────────────────────────────────────────────
  // Replace these placeholders with your actual API credentials and base URL.
  static const String _apiKey = 'YOUR_API_KEY_HERE';
  static const String _baseUrl = 'https://your-api-base-url.com';
  // ──────────────────────────────────────────────────────────────────────────

  /// Sends a single face image to the /detect endpoint and returns the
  /// detected gender as a String ("Male", "Female", or "Error").
  Future<String> getGender(String imagePath) async {
    try {
      final uri = Uri.parse('$_baseUrl/detect');

      final request = http.MultipartRequest('POST', uri)
        ..headers.addAll({
          'Authorization': 'Bearer $_apiKey',
          'Accept': 'application/json',
        })
        ..files.add(
          await http.MultipartFile.fromPath('image', imagePath),
        );

      final streamedResponse = await request.send().timeout(
        const Duration(seconds: 30),
      );
      final response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;

        // ── Adjust the JSON key path to match your API's response schema ──
        // Example response: { "gender": "Male", "confidence": 0.97 }
        final gender = data['gender'] as String? ?? 'Unknown';
        return gender;
      } else {
        return 'Error (${response.statusCode})';
      }
    } catch (e) {
      // ── SIMULATION FALLBACK ─────────────────────────────────────────────
      // Remove this block once you have a real API wired up.
      await Future.delayed(const Duration(seconds: 2));
      return _simulateGenderDetection(imagePath);
      // ────────────────────────────────────────────────────────────────────
    }
  }

  /// Sends two face images to the /compare endpoint and returns true if the
  /// faces belong to the same person, or false if they do not match.
  Future<bool> compareFaces(String imagePath1, String imagePath2) async {
    try {
      final uri = Uri.parse('$_baseUrl/compare');

      final request = http.MultipartRequest('POST', uri)
        ..headers.addAll({
          'Authorization': 'Bearer $_apiKey',
          'Accept': 'application/json',
        })
        ..files.addAll([
          await http.MultipartFile.fromPath('image1', imagePath1),
          await http.MultipartFile.fromPath('image2', imagePath2),
        ]);

      final streamedResponse = await request.send().timeout(
        const Duration(seconds: 30),
      );
      final response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;

        // ── Adjust the JSON key path to match your API's response schema ──
        // Example response: { "match": true, "similarity": 0.91 }
        final match = data['match'] as bool? ?? false;
        return match;
      } else {
        return false;
      }
    } catch (e) {
      // ── SIMULATION FALLBACK ─────────────────────────────────────────────
      // Remove this block once you have a real API wired up.
      await Future.delayed(const Duration(seconds: 2));
      return _simulateFaceComparison(imagePath1, imagePath2);
      // ────────────────────────────────────────────────────────────────────
    }
  }

  // ─── SIMULATION HELPERS ──────────────────────────────────────────────────
  // These methods provide deterministic mock responses so the app is fully
  // testable without a live API.  Delete them once you have real endpoints.

  String _simulateGenderDetection(String imagePath) {
    // Alternate between Male / Female based on the filename's hashCode so
    // each captured photo gets a consistent (but fake) result.
    return imagePath.hashCode.isEven ? 'Male' : 'Female';
  }

  bool _simulateFaceComparison(String imagePath1, String imagePath2) {
    // Returns true ~70 % of the time so you can test both success and failure
    // paths in the UI without any network dependency.
    final combined = (imagePath1.length + imagePath2.length);
    return combined % 3 != 0;
  }
}