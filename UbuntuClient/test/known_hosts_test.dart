import 'package:flutter_test/flutter_test.dart';
import 'package:ubuntu_soft_router/core/known_hosts.dart';

void main() {
  test('checkHostKey：无记录=首见；相同=通过；不同=变化', () {
    expect(checkHostKey(null, 'SHA256:a'), HostKeyVerdict.firstSeen);
    expect(checkHostKey('', 'SHA256:a'), HostKeyVerdict.firstSeen);
    expect(checkHostKey('SHA256:a', 'SHA256:a'), HostKeyVerdict.ok);
    expect(checkHostKey('SHA256:a', 'SHA256:b'), HostKeyVerdict.changed);
  });
}
