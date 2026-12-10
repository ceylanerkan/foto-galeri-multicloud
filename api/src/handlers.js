import { randomUUID } from 'node:crypto';
import { isValidCallbackSecret } from './lib/auth.js';
import { HttpError, notFound, unauthorized } from './lib/errors.js';
import { originalKeyFor } from './lib/keys.js';
import { validateProcessedCallback, validateUploadRequest } from './lib/validation.js';

const json = (status, body) => ({ status, jsonBody: body });

async function readJson(request) {
  try {
    return await request.json();
  } catch {
    return null;
  }
}

/** Beklenen hatalari durum koduyla dondurur; beklenmeyenleri loglar ve ayrinti sizdirmaz. */
function withErrors(handler) {
  return async (request, context) => {
    try {
      return await handler(request, context);
    } catch (err) {
      if (err instanceof HttpError) {
        context.warn(`${request.method} ${request.url} -> ${err.status}: ${err.message}`);
        return json(err.status, { error: err.message });
      }
      context.error(err);
      return json(500, { error: 'Internal server error' });
    }
  };
}

/**
 * API'nin HTTP handler'lari. Bagimliliklar disaridan verilir:
 * Azure'da gercek servisler (src/functions/photos.js), testlerde sahteleri.
 *
 * @param {object} deps
 * @param {(request) => Promise<{ userId: string }>} deps.authenticate  Entra ID token dogrulamasi
 * @param {() => import('@azure/cosmos').Container} deps.photos         Cosmos DB "photos" container'i
 * @param {(key: string, contentType: string) => Promise<string>} deps.presignUpload
 * @param {(key: string) => Promise<string>} deps.presignDownload
 * @param {() => string | undefined} deps.callbackSecret                Lambda ile ortak sir (Key Vault)
 */
export function createHandlers({
  authenticate,
  photos,
  presignUpload,
  presignDownload,
  callbackSecret,
  newId = randomUUID,
  now = () => new Date(),
}) {
  // Kullanicinin yukleme baslatmasi: Cosmos DB'ye "processing" kaydi + S3 presigned PUT URL
  const createUploadUrl = withErrors(async (request, context) => {
    const user = await authenticate(request);
    const { fileName, contentType, size, ext } = validateUploadRequest(await readJson(request));

    const id = newId();
    const originalKey = originalKeyFor(user.userId, id, ext);
    await photos().items.create({
      id,
      userId: user.userId,
      fileName,
      contentType,
      size,
      originalKey,
      thumbnailKey: null,
      status: 'processing',
      createdAt: now().toISOString(),
    });

    const uploadUrl = await presignUpload(originalKey, contentType);
    context.log(`Upload URL created for photo ${id}`);
    return json(201, { id, uploadUrl, contentType });
  });

  // Kullanicinin kendi fotograflari (+ goruntuleme icin presigned GET URL'leri)
  const listPhotos = withErrors(async (request) => {
    const user = await authenticate(request);
    const { resources } = await photos()
      .items.query(
        {
          query: 'SELECT * FROM c WHERE c.userId = @userId ORDER BY c.createdAt DESC',
          parameters: [{ name: '@userId', value: user.userId }],
        },
        { partitionKey: user.userId },
      )
      .fetchAll();

    const items = await Promise.all(
      resources.map(async (p) => ({
        id: p.id,
        fileName: p.fileName,
        status: p.status,
        createdAt: p.createdAt,
        width: p.width ?? null,
        height: p.height ?? null,
        thumbnailUrl: p.status === 'ready' && p.thumbnailKey ? await presignDownload(p.thumbnailKey) : null,
        originalUrl: p.status === 'processing' ? null : await presignDownload(p.originalKey),
      })),
    );
    return json(200, { photos: items });
  });

  // AWS Lambda'nin callback'i: thumbnail hazir (veya hata). Ortak secret header ile korunur.
  const markProcessed = withErrors(async (request, context) => {
    if (!isValidCallbackSecret(request.headers.get('x-callback-secret'), callbackSecret())) {
      throw unauthorized('Invalid callback secret');
    }
    const id = request.params.id;
    const { userId, ...fields } = validateProcessedCallback(id, await readJson(request));

    const item = photos().item(id, userId);
    const { resource } = await item.read();
    if (!resource) throw notFound('Photo not found');

    await item.replace({ ...resource, ...fields, processedAt: now().toISOString() });
    context.log(`Photo ${id} marked ${fields.status}`);
    return { status: 204 };
  });

  // Deploy sonrasi duman testi icin; hicbir veri dondurmez
  const health = async () => json(200, { status: 'ok' });

  return { createUploadUrl, listPhotos, markProcessed, health };
}
