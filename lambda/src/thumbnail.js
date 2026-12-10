import sharp from 'sharp';

/**
 * Goruntuyu en fazla maxSize x maxSize kutusuna sigdirip JPEG'e cevirir.
 * EXIF yonunu uygular (telefon fotograflari yan donmesin); kucuk resimleri buyutmez.
 */
export async function makeThumbnail(input, maxSize) {
  const { data, info } = await sharp(input, { failOn: 'error', limitInputPixels: 50_000_000 })
    .rotate()
    .resize({ width: maxSize, height: maxSize, fit: 'inside', withoutEnlargement: true })
    .jpeg({ quality: 80, mozjpeg: true })
    .toBuffer({ resolveWithObject: true });
  return { data, width: info.width, height: info.height };
}
