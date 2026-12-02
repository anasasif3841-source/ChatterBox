
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class CloudinaryService {
  static const String _cloudName = 'gofpnxj9';
  static const String _uploadPreset = 'chatterbox_upload';

  Future<String> uploadImage({
    required Uint8List imageBytes,
    required String fileName,
  }) async {
    if (imageBytes.isEmpty) {
      throw Exception('Selected image is empty.');
    }

    final uri = Uri.parse(
      'https://api.cloudinary.com/v1_1/$_cloudName/image/upload',
    );

    final request = http.MultipartRequest('POST', uri)
      ..fields['upload_preset'] = _uploadPreset
      ..files.add(
        http.MultipartFile.fromBytes(
          'file',
          imageBytes,
          filename: fileName,
        ),
      );

    final streamedResponse = await request.send().timeout(
      const Duration(seconds: 60),
    );

    final response = await http.Response.fromStream(streamedResponse);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      String message = 'Image upload failed.';

      try {
        final data = jsonDecode(response.body);
        message = data['error']?['message']?.toString() ?? message;
      } catch (_) {
        // Keep the default error message.
      }

      throw Exception(message);
    }

    final result = jsonDecode(response.body);

    final secureUrl = result['secure_url']?.toString();

    if (secureUrl == null ||
        !secureUrl.startsWith('https://')) {
      throw Exception('Cloudinary did not return a valid image URL.');
    }

    return secureUrl;
  }
}
