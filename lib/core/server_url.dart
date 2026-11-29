/// Completes a server address typed without a scheme.
///
/// - `http://` / `https://` given: kept as is (only trailing slashes are removed).
/// - a plain domain name (`myhost.tailnet.ts.net`, `ele.example.org`): `https://` - public names are
///   served with TLS (Tailscale Funnel / Serve, a reverse proxy).
/// - `localhost`, an IP address, a `.local` name, or an explicit port other than 443
///   (`192.168.1.5:8420`, `myhost:8420`): `http://` - the server itself, without TLS.
String normalizeServerUrl(String input) {
  var s = input.trim();
  while (s.endsWith('/')) {
    s = s.substring(0, s.length - 1);
  }
  if (s.isEmpty) return s;
  final scheme = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://');
  if (scheme.hasMatch(s)) return s;

  final authority = s.split('/').first;
  String host;
  String? port;
  if (authority.startsWith('[')) {
    // IPv6 literal: [::1]:8420
    final end = authority.indexOf(']');
    host = end > 0 ? authority.substring(1, end) : authority;
    final rest = end > 0 ? authority.substring(end + 1) : '';
    port = rest.startsWith(':') ? rest.substring(1) : null;
  } else {
    final i = authority.lastIndexOf(':');
    host = i >= 0 ? authority.substring(0, i) : authority;
    port = i >= 0 ? authority.substring(i + 1) : null;
  }
  host = host.toLowerCase();
  final ipv4 = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(host);
  final local = host == 'localhost' || host.endsWith('.local') || ipv4 || authority.startsWith('[');
  final plainPort = port != null && port.isNotEmpty && port != '443';
  return '${local || plainPort ? 'http' : 'https'}://$s';
}
