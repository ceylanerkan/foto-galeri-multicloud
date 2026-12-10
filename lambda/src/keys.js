const UUID = '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
const UPLOAD_KEY = new RegExp(`^uploads/(${UUID})/(${UUID})\\.(jpg|png|webp)$`, 'i');

/** S3 olay kaydindaki anahtar URL-kodludur (bosluk '+' olarak gelir). */
export function decodeS3Key(rawKey) {
  return decodeURIComponent(rawKey.replace(/\+/g, ' '));
}

/** uploads/<userId>/<photoId>.<ext> -> { userId, photoId, ext }; beklenmeyen anahtar icin null. */
export function parseUploadKey(key) {
  const match = UPLOAD_KEY.exec(key);
  return match ? { userId: match[1], photoId: match[2], ext: match[3].toLowerCase() } : null;
}

export function thumbnailKeyFor(userId, photoId) {
  return `thumbnails/${userId}/${photoId}.jpg`;
}
