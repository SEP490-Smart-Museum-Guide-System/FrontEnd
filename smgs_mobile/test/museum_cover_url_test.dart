import 'package:flutter_test/flutter_test.dart';
import 'package:smgs_mobile/core/network/api_config.dart';

void main() {
  test('artifact audio follows the configured API and keeps its query', () {
    final previousHost = ApiConfig.customHost;
    addTearDown(() => ApiConfig.customHost = previousHost);
    ApiConfig.customHost = 'https://museum.example';
    const path = '/api/artifacts/6/media/13/file?lang=vi';
    expect(
      ApiConfig.mediaUrl('https://previous.example$path'),
      'https://museum.example$path',
    );
  });

  test('uploaded GLB links use the configured API host', () {
    final previousHost = ApiConfig.customHost;
    addTearDown(() => ApiConfig.customHost = previousHost);
    ApiConfig.customHost = 'https://museum.example';
    const path = '/api/artifacts/2/model-3d/file';
    expect(
      ApiConfig.mediaUrl('http://localhost:5169$path'),
      'https://museum.example$path',
    );
  });

  test('museum uploads use the API host configured on the phone', () {
    final previousHost = ApiConfig.customHost;
    addTearDown(() => ApiConfig.customHost = previousHost);
    ApiConfig.customHost = 'http://192.168.1.20:5169';
    const path = '/api/museums/7/image/cover.png';
    for (final url in [path, 'http://127.0.0.1:5173$path']) {
      expect(ApiConfig.mediaUrl(url), 'http://192.168.1.20:5169$path');
    }
    const external = 'https://cdn.example.com/museum.png';
    expect(ApiConfig.mediaUrl(external), external);
  });
}
