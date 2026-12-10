import { app } from '@azure/functions';
import { createHandlers } from '../handlers.js';
import { verifyAccessToken } from '../lib/auth.js';
import { photosContainer } from '../lib/cosmos.js';
import { presignDownload, presignUpload } from '../lib/s3.js';

// Gercek bagimliliklar: Entra ID JWKS, Cosmos DB (managed identity), S3 presign (Key Vault'taki IAM anahtari)
const handlers = createHandlers({
  authenticate: (request) =>
    verifyAccessToken(request.headers.get('authorization'), {
      tenantId: process.env.ENTRA_TENANT_ID,
      clientId: process.env.API_CLIENT_ID,
      requiredScope: process.env.API_SCOPE ?? 'access_as_user',
    }),
  photos: photosContainer,
  presignUpload,
  presignDownload,
  callbackSecret: () => process.env.CALLBACK_SECRET,
});

// authLevel 'anonymous': Functions anahtari kullanilmaz; kimlik dogrulama handler'larda yapilir
// (kullanici istekleri: Entra ID token'i, Lambda callback'i: x-callback-secret).
app.http('createUploadUrl', {
  route: 'photos/upload-url',
  methods: ['POST'],
  authLevel: 'anonymous',
  handler: handlers.createUploadUrl,
});

app.http('listPhotos', {
  route: 'photos',
  methods: ['GET'],
  authLevel: 'anonymous',
  handler: handlers.listPhotos,
});

app.http('markProcessed', {
  route: 'photos/{id}/processed',
  methods: ['POST'],
  authLevel: 'anonymous',
  handler: handlers.markProcessed,
});

app.http('health', {
  route: 'health',
  methods: ['GET'],
  authLevel: 'anonymous',
  handler: handlers.health,
});
