import { GetObjectCommand, PutObjectCommand, S3Client } from '@aws-sdk/client-s3';
import { getSignedUrl } from '@aws-sdk/s3-request-presigner';

const UPLOAD_URL_TTL_SECONDS = 5 * 60;
const DOWNLOAD_URL_TTL_SECONDS = 15 * 60;

let client;

/**
 * Kimlik bilgileri ortam degiskenlerinden (AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY) gelir;
 * bunlar Function App'te Key Vault reference olarak tanimlidir.
 */
function s3() {
  client ??= new S3Client({
    region: process.env.S3_REGION,
    // Varsayilan checksum, presigned PUT URL'lerine bos govdenin checksum'ini ekler ve
    // tarayicidan yuklemeyi bozar; sadece gerektiginde hesaplansin.
    requestChecksumCalculation: 'WHEN_REQUIRED',
    responseChecksumValidation: 'WHEN_REQUIRED',
  });
  return client;
}

export function presignUpload(key, contentType) {
  const command = new PutObjectCommand({ Bucket: process.env.S3_BUCKET, Key: key, ContentType: contentType });
  return getSignedUrl(s3(), command, { expiresIn: UPLOAD_URL_TTL_SECONDS });
}

export function presignDownload(key) {
  const command = new GetObjectCommand({ Bucket: process.env.S3_BUCKET, Key: key });
  return getSignedUrl(s3(), command, { expiresIn: DOWNLOAD_URL_TTL_SECONDS });
}
