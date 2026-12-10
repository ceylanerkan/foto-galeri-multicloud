import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { MAX_UPLOAD_BYTES, validateProcessedCallback, validateUploadRequest } from '../src/lib/validation.js';

const photoId = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const userId = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';

describe('validateUploadRequest', () => {
  it('gecerli istegi kabul eder ve uzantiyi belirler', () => {
    assert.deepEqual(validateUploadRequest({ fileName: ' tatil.jpg ', contentType: 'image/jpeg', size: 1234 }), {
      fileName: 'tatil.jpg',
      contentType: 'image/jpeg',
      size: 1234,
      ext: 'jpg',
    });
  });

  it('desteklenmeyen tipi reddeder', () => {
    assert.throws(() => validateUploadRequest({ fileName: 'a.gif', contentType: 'image/gif', size: 10 }), { status: 400 });
    assert.throws(() => validateUploadRequest({ fileName: 'a.html', contentType: 'text/html', size: 10 }), { status: 400 });
  });

  it('buyuk veya gecersiz boyutu reddeder', () => {
    const base = { fileName: 'a.png', contentType: 'image/png' };
    assert.throws(() => validateUploadRequest({ ...base, size: MAX_UPLOAD_BYTES + 1 }), { status: 400 });
    assert.throws(() => validateUploadRequest({ ...base, size: 0 }), { status: 400 });
    assert.throws(() => validateUploadRequest({ ...base, size: '100' }), { status: 400 });
  });

  it('bos veya cok uzun dosya adini reddeder', () => {
    assert.throws(() => validateUploadRequest({ fileName: '  ', contentType: 'image/png', size: 1 }), { status: 400 });
    assert.throws(() => validateUploadRequest({ fileName: 'x'.repeat(201), contentType: 'image/png', size: 1 }), { status: 400 });
  });

  it('govde yoksa reddeder', () => {
    assert.throws(() => validateUploadRequest(null), { status: 400 });
  });
});

describe('validateProcessedCallback', () => {
  it('ready bildirimini kabul eder', () => {
    const body = { userId, status: 'ready', thumbnailKey: `thumbnails/${userId}/${photoId}.jpg`, width: 400, height: 300 };
    assert.deepEqual(validateProcessedCallback(photoId, body), body);
  });

  it('beklenmeyen thumbnail anahtarini reddeder', () => {
    const body = { userId, status: 'ready', thumbnailKey: 'uploads/baska/dosya.jpg' };
    assert.throws(() => validateProcessedCallback(photoId, body), { status: 400 });
  });

  it('failed bildirimini kabul eder ve hatayi kisaltir', () => {
    const result = validateProcessedCallback(photoId, { userId, status: 'failed', error: 'x'.repeat(500) });
    assert.equal(result.status, 'failed');
    assert.equal(result.error.length, 200);
  });

  it('gecersiz id, userId ve durumu reddeder', () => {
    assert.throws(() => validateProcessedCallback('../etc', { userId, status: 'failed' }), { status: 400 });
    assert.throws(() => validateProcessedCallback(photoId, { userId: 'x', status: 'failed' }), { status: 400 });
    assert.throws(() => validateProcessedCallback(photoId, { userId, status: 'deleted' }), { status: 400 });
  });
});
