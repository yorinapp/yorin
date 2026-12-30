import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/player/dead_end_reason.dart';

void main() {
  test('parsing errors read as an unsupported format', () {
    expect(DeadEndReason.describe('ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED'), DeadEndReason.format);
  });

  test('http statuses read as a refusal', () {
    expect(DeadEndReason.describe('HTTP 403'), DeadEndReason.refused);
    expect(DeadEndReason.describe('ERROR_CODE_IO_BAD_HTTP_STATUS'), DeadEndReason.refused);
  });

  test('an HTML answer has its own sentence', () {
    expect(DeadEndReason.describe('NOT_A_VIDEO'), DeadEndReason.notVideo);
  });

  test('network and decoder failures', () {
    expect(DeadEndReason.describe('ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT'), DeadEndReason.network);
    expect(DeadEndReason.describe('ERROR_CODE_DECODER_INIT_FAILED'), DeadEndReason.decoder);
    expect(DeadEndReason.describe('ERROR_CODE_DECODING_FORMAT_UNSUPPORTED'), DeadEndReason.decoder);
  });

  test('an unknown failure has none', () {
    expect(DeadEndReason.describe('Timed out'), isNull);
  });
}
