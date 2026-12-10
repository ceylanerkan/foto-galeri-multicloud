import { getApiToken } from './auth.js';
import { config } from './config.js';

async function callApi(path, options = {}) {
  const token = await getApiToken();
  const response = await fetch(`${config.apiBaseUrl}${path}`, {
    ...options,
    headers: { ...options.headers, Authorization: `Bearer ${token}` },
  });
  if (!response.ok) {
    const body = await response.json().catch(() => ({}));
    throw new Error(body.error ?? `API hatası (HTTP ${response.status})`);
  }
  return response.status === 204 ? null : response.json();
}

export async function listPhotos() {
  const { photos } = await callApi('/api/photos');
  return photos;
}

export function requestUploadUrl(file) {
  return callApi('/api/photos/upload-url', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ fileName: file.name, contentType: file.type, size: file.size }),
  });
}

/** Dosya API'den gecmez: presigned URL ile dogrudan S3'e yuklenir. */
export async function uploadToS3(uploadUrl, file, contentType) {
  const response = await fetch(uploadUrl, {
    method: 'PUT',
    headers: { 'Content-Type': contentType },
    body: file,
  });
  if (!response.ok) throw new Error(`S3 yükleme hatası (HTTP ${response.status})`);
}
