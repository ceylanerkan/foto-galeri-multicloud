import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { GetObjectCommand, PutObjectCommand, S3Client } from '@aws-sdk/client-s3';
import { GetSecretValueCommand, SecretsManagerClient } from '@aws-sdk/client-secrets-manager';
import sharp from 'sharp';
// Sozlesme testi: Lambda'nin gonderdigi bildirim, Azure API'nin dogrulamasindan gecmeli
import { validateProcessedCallback } from '../../api/src/lib/validation.js';

const API = 'https://func.example.test';
const SECRET_ARN = 'arn:aws:secretsmanager:eu-north-1:000000000000:secret:fotogaleri/lambda-callback-secret';
const USER = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const PHOTO = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';

process.env.AWS_REGION = 'eu-north-1';
process.env.API_BASE_URL = API;
process.env.CALLBACK_SECRET_ARN = SECRET_ARN;
process.env.THUMBNAIL_WIDTH = '400';
const { handler } = await import('../src/index.js');

const png = await sharp({ create: { width: 1600, height: 1200, channels: 3, background: '#3366cc' } }).png().toBuffer();

const s3Event = (key, size = png.length) => ({
  Records: [{ eventName: 'ObjectCreated:Put', s3: { bucket: { name: 'fotogaleri-photos-test' }, object: { key, size } } }],
});

/** AWS SDK ve fetch'i sahteleriyle degistirir; yapilan cagrilari kaydeder. */
function mockCloud(t, { object = png, apiStatus = 204 } = {}) {
  const calls = { s3: [], secrets: [], fetch: [] };
  t.mock.method(console, 'log', () => {});
  t.mock.method(console, 'warn', () => {});
  t.mock.method(console, 'error', () => {});
  t.mock.method(S3Client.prototype, 'send', async (command) => {
    calls.s3.push(command);
    if (command instanceof GetObjectCommand) {
      return { Body: { transformToByteArray: async () => new Uint8Array(object) } };
    }
    if (command instanceof PutObjectCommand) return {};
    throw new Error(`beklenmeyen S3 komutu: ${command.constructor.name}`);
  });
  t.mock.method(SecretsManagerClient.prototype, 'send', async (command) => {
    calls.secrets.push(command);
    assert.ok(command instanceof GetSecretValueCommand);
    return { SecretString: 'ortak-sir' };
  });
  t.mock.method(globalThis, 'fetch', async (url, init) => {
    calls.fetch.push({ url, init, body: JSON.parse(init.body) });
    return new Response(null, { status: apiStatus });
  });
  return calls;
}

describe('thumbnail Lambda handler', () => {
  it('uploads/ olayinda thumbnail uretir, thumbnails/ altina yazar ve API\'ye "ready" bildirir', async (t) => {
    const calls = mockCloud(t);

    await handler(s3Event(`uploads/${USER}/${PHOTO}.png`));

    const [get, put] = calls.s3;
    assert.ok(get instanceof GetObjectCommand);
    assert.equal(get.input.Key, `uploads/${USER}/${PHOTO}.png`);
    assert.ok(put instanceof PutObjectCommand);
    assert.equal(put.input.Key, `thumbnails/${USER}/${PHOTO}.jpg`);
    assert.equal(put.input.ContentType, 'image/jpeg');
    const meta = await sharp(put.input.Body).metadata();
    assert.deepEqual([meta.format, meta.width, meta.height], ['jpeg', 400, 300]);

    assert.equal(calls.fetch.length, 1);
    const { url, init, body } = calls.fetch[0];
    assert.equal(url, `${API}/api/photos/${PHOTO}/processed`);
    assert.equal(init.method, 'POST');
    assert.equal(init.headers['x-callback-secret'], 'ortak-sir');
    assert.deepEqual(body, { userId: USER, status: 'ready', thumbnailKey: `thumbnails/${USER}/${PHOTO}.jpg`, width: 400, height: 300 });
    // Sozlesme: API bu govdeyi kabul eder
    assert.deepEqual(validateProcessedCallback(PHOTO, body), body);
  });

  it('buyuk harfli uzantiyi kabul eder ve orijinal anahtari aynen okur', async (t) => {
    const calls = mockCloud(t);
    await handler(s3Event(`uploads/${USER}/${PHOTO}.JPG`));
    assert.equal(calls.s3[0].input.Key, `uploads/${USER}/${PHOTO}.JPG`);
    assert.equal(calls.fetch[0].body.status, 'ready');
  });

  it('bozuk dosyada thumbnail yazmaz, API\'ye "failed" bildirir', async (t) => {
    const calls = mockCloud(t, { object: Buffer.from('resim degil') });

    await handler(s3Event(`uploads/${USER}/${PHOTO}.jpg`, 11));

    assert.equal(calls.s3.filter((c) => c instanceof PutObjectCommand).length, 0);
    const { body } = calls.fetch[0];
    assert.equal(body.status, 'failed');
    assert.equal(validateProcessedCallback(PHOTO, body).status, 'failed'); // sozlesme
  });

  it('10 MB\'tan buyuk dosyayi indirmeden "failed" bildirir', async (t) => {
    const calls = mockCloud(t);
    await handler(s3Event(`uploads/${USER}/${PHOTO}.jpg`, 11 * 1024 * 1024));
    assert.equal(calls.s3.length, 0);
    assert.equal(calls.fetch[0].body.status, 'failed');
  });

  it('uploads/ duzenine uymayan anahtarlari yok sayar (thumbnail dongusu olmaz)', async (t) => {
    const calls = mockCloud(t);
    await handler(s3Event(`thumbnails/${USER}/${PHOTO}.jpg`));
    await handler(s3Event('uploads/baska-bir-dosya.jpg'));
    assert.equal(calls.s3.length, 0);
    assert.equal(calls.fetch.length, 0);
  });

  it('API callback basarisizsa hata firlatir (Lambda tekrar dener)', async (t) => {
    mockCloud(t, { apiStatus: 503 });
    await assert.rejects(handler(s3Event(`uploads/${USER}/${PHOTO}.png`)), /1 record\(s\) failed/);
  });

  it('bos olayda hicbir sey yapmaz', async (t) => {
    const calls = mockCloud(t);
    await handler({ Records: [] });
    assert.equal(calls.s3.length + calls.fetch.length, 0);
  });
});
