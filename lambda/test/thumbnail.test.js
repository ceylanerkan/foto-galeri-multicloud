import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import sharp from 'sharp';
import { makeThumbnail } from '../src/thumbnail.js';

const image = (width, height, format = 'png') =>
  sharp({ create: { width, height, channels: 3, background: { r: 200, g: 80, b: 40 } } })[format]().toBuffer();

describe('makeThumbnail', () => {
  it('buyuk resmi en-boy oranini koruyarak kucultur ve JPEG yapar', async () => {
    const result = await makeThumbnail(await image(1600, 1200), 400);
    assert.equal(result.width, 400);
    assert.equal(result.height, 300);
    assert.equal((await sharp(result.data).metadata()).format, 'jpeg');
  });

  it('dikey resmi yukseklige gore sigdirir', async () => {
    const result = await makeThumbnail(await image(600, 1200, 'webp'), 400);
    assert.equal(result.width, 200);
    assert.equal(result.height, 400);
  });

  it('kucuk resmi buyutmez', async () => {
    const result = await makeThumbnail(await image(120, 80, 'jpeg'), 400);
    assert.equal(result.width, 120);
    assert.equal(result.height, 80);
  });

  it('resim olmayan veriyi reddeder', async () => {
    await assert.rejects(makeThumbnail(Buffer.from('bu bir resim degil'), 400));
  });
});
