import { badRequest } from './errors.js';

export const MAX_UPLOAD_BYTES = 10 * 1024 * 1024;

const EXTENSIONS = {
  'image/jpeg': 'jpg',
  'image/png': 'png',
  'image/webp': 'webp',
};

/** POST /api/photos/upload-url govdesini dogrular. */
export function validateUploadRequest(body) {
  if (!body || typeof body !== 'object') throw badRequest('JSON body required');
  const { fileName, contentType, size } = body;

  if (typeof fileName !== 'string' || fileName.trim() === '' || fileName.length > 200) {
    throw badRequest('fileName must be 1-200 characters');
  }
  const ext = EXTENSIONS[contentType];
  if (!ext) throw badRequest(`contentType must be one of: ${Object.keys(EXTENSIONS).join(', ')}`);
  if (!Number.isInteger(size) || size <= 0 || size > MAX_UPLOAD_BYTES) {
    throw badRequest(`size must be between 1 and ${MAX_UPLOAD_BYTES} bytes`);
  }

  return { fileName: fileName.trim(), contentType, size, ext };
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** POST /api/photos/{id}/processed govdesini (Lambda'dan gelir) dogrular. */
export function validateProcessedCallback(id, body) {
  if (!UUID.test(id ?? '')) throw badRequest('invalid photo id');
  if (!body || typeof body !== 'object') throw badRequest('JSON body required');
  const { userId, status, thumbnailKey, width, height, error } = body;

  if (!UUID.test(userId ?? '')) throw badRequest('invalid userId');
  if (status === 'ready') {
    const expectedKey = `thumbnails/${userId}/${id}.jpg`;
    if (thumbnailKey !== expectedKey) throw badRequest('unexpected thumbnailKey');
    return { userId, status, thumbnailKey, width: toDimension(width), height: toDimension(height) };
  }
  if (status === 'failed') {
    return { userId, status, error: typeof error === 'string' ? error.slice(0, 200) : 'unknown error' };
  }
  throw badRequest('status must be ready or failed');
}

function toDimension(value) {
  return Number.isInteger(value) && value > 0 ? value : null;
}
