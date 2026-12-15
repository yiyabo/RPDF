import test from 'node:test';
import assert from 'node:assert/strict';
import { endpoint, decoder } from '../web/provider.js';
test('URL normalization retains origin and rejects remote plaintext', () => {
  assert.equal(endpoint('https://example.org/v1/'), 'https://example.org/v1/chat/completions');
  assert.equal(
    endpoint('http://localhost:2600/v1/chat/completions'),
    'http://localhost:2600/v1/chat/completions',
  );
  for (const s of [
    'http://example.org',
    'https://user@foo.org',
    'file:///tmp/test',
    'https://foo.org/?key=x',
  ])
    assert.throws(() => endpoint(s));
});
test('Chinese SSE split at arbitrary UTF-8 byte boundaries', () => {
  const d = decoder(() => {});
  for (const b of new TextEncoder().encode(
    'data: {"choices":[{"delta":{"content":"译文"}}]}\r\n\r\ndata: [DONE]\n',
  ))
    d.feed([b]);
  assert.equal(d.finish(), '译文');
});
test('non-streaming response', () => {
  const d = decoder(() => {});
  d.feed(new TextEncoder().encode('{"choices":[{"message":{"content":"OK"}}]}'));
  assert.equal(d.finish(), 'OK');
});
