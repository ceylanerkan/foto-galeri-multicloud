import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { decodeS3Key, parseUploadKey, thumbnailKeyFor } from '../src/keys.js';

const userId = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
const photoId = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';

describe('keys', () => {
  it('upload anahtarini cozer', () => {
    assert.deepEqual(parseUploadKey(`uploads/${userId}/${photoId}.JPG`), { userId, photoId, ext: 'jpg' });
  });

  it('beklenmeyen anahtarlari reddeder', () => {
    assert.equal(parseUploadKey(`thumbnails/${userId}/${photoId}.jpg`), null);
    assert.equal(parseUploadKey(`uploads/${userId}/${photoId}.gif`), null);
    assert.equal(parseUploadKey(`uploads/../${photoId}.jpg`), null);
    assert.equal(parseUploadKey('uploads/x/y.jpg'), null);
  });

  it('URL-kodlu S3 anahtarini cozer', () => {
    assert.equal(decodeS3Key('uploads/a+b/c%C3%BC.jpg'), 'uploads/a b/cü.jpg');
  });

  it('thumbnail anahtari uretir', () => {
    assert.equal(thumbnailKeyFor(userId, photoId), `thumbnails/${userId}/${photoId}.jpg`);
  });
});
