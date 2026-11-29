import 'package:ele_app/core/server_url.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a bare domain gets https, local addresses and ports get http', () {
    expect(normalizeServerUrl('myhost.tailnet.ts.net'), 'https://myhost.tailnet.ts.net');
    expect(normalizeServerUrl('  ele.example.org/ '), 'https://ele.example.org');
    expect(normalizeServerUrl('ele.example.org:443'), 'https://ele.example.org:443');
    expect(normalizeServerUrl('192.168.1.5:8420'), 'http://192.168.1.5:8420');
    expect(normalizeServerUrl('127.0.0.1'), 'http://127.0.0.1');
    expect(normalizeServerUrl('localhost:8420'), 'http://localhost:8420');
    expect(normalizeServerUrl('raspberrypi.local'), 'http://raspberrypi.local');
    expect(normalizeServerUrl('myhost:8420'), 'http://myhost:8420');
    expect(normalizeServerUrl('[::1]:8420'), 'http://[::1]:8420');
  });

  test('an explicit scheme is kept', () {
    expect(normalizeServerUrl('http://ele.example.org/'), 'http://ele.example.org');
    expect(normalizeServerUrl('HTTPS://Host.ts.net'), 'HTTPS://Host.ts.net');
    expect(normalizeServerUrl(''), '');
  });
}
