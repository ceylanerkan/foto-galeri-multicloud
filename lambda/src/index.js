import { GetObjectCommand, PutObjectCommand, S3Client } from '@aws-sdk/client-s3';
import { GetSecretValueCommand, SecretsManagerClient } from '@aws-sdk/client-secrets-manager';
import { decodeS3Key, parseUploadKey, thumbnailKeyFor } from './keys.js';
import { makeThumbnail } from './thumbnail.js';

const MAX_INPUT_BYTES = 10 * 1024 * 1024;
const THUMBNAIL_WIDTH = Number(process.env.THUMBNAIL_WIDTH ?? 400);

const s3 = new S3Client({});
const secrets = new SecretsManagerClient({});
let callbackSecret;

/** Ortak sir Secrets Manager'dan bir kez okunur, sicak calismalarda bellekte tutulur. */
async function getCallbackSecret() {
  if (!callbackSecret) {
    const result = await secrets.send(new GetSecretValueCommand({ SecretId: process.env.CALLBACK_SECRET_ARN }));
    callbackSecret = result.SecretString;
  }
  return callbackSecret;
}

/** Azure'daki API'ye sonucu bildirir (cross-cloud cagri). */
async function notifyApi(photoId, body) {
  const url = `${process.env.API_BASE_URL}/api/photos/${encodeURIComponent(photoId)}/processed`;
  const response = await fetch(url, {
    method: 'POST',
    headers: { 'content-type': 'application/json', 'x-callback-secret': await getCallbackSecret() },
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(15_000),
  });
  if (!response.ok) throw new Error(`API callback failed with HTTP ${response.status}`);
}

async function processRecord(record) {
  const bucket = record.s3.bucket.name;
  const key = decodeS3Key(record.s3.object.key);
  const parsed = parseUploadKey(key);
  if (!parsed) {
    console.warn(JSON.stringify({ message: 'Beklenmeyen anahtar, atlaniyor', key }));
    return;
  }
  const { userId, photoId } = parsed;

  let result;
  try {
    if (record.s3.object.size > MAX_INPUT_BYTES) throw new Error('File is larger than 10 MB');
    const object = await s3.send(new GetObjectCommand({ Bucket: bucket, Key: key }));
    const input = Buffer.from(await object.Body.transformToByteArray());
    const thumbnail = await makeThumbnail(input, THUMBNAIL_WIDTH);
    const thumbnailKey = thumbnailKeyFor(userId, photoId);
    await s3.send(
      new PutObjectCommand({ Bucket: bucket, Key: thumbnailKey, Body: thumbnail.data, ContentType: 'image/jpeg' }),
    );
    result = { userId, status: 'ready', thumbnailKey, width: thumbnail.width, height: thumbnail.height };
    console.log(JSON.stringify({ message: 'Thumbnail olusturuldu', photoId, thumbnailKey }));
  } catch (err) {
    // Bozuk/desteklenmeyen dosya: tekrar denemenin anlami yok, API'ye "failed" bildir
    console.error(JSON.stringify({ message: 'Thumbnail olusturulamadi', photoId, error: err.message }));
    result = { userId, status: 'failed', error: err.message };
  }

  await notifyApi(photoId, result);
}

export async function handler(event) {
  const outcomes = await Promise.allSettled((event.Records ?? []).map(processRecord));
  const failures = outcomes.filter((o) => o.status === 'rejected');
  for (const f of failures) console.error(JSON.stringify({ message: 'Kayit islenemedi', error: f.reason?.message }));
  // Hata firlatilirsa Lambda asenkron cagriyi otomatik olarak tekrar dener (API gecici olarak kapaliysa)
  if (failures.length > 0) throw new Error(`${failures.length} record(s) failed`);
}
