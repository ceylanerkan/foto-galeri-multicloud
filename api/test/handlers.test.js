import assert from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import { createHandlers } from '../src/handlers.js';
import { unauthorized } from '../src/lib/errors.js';

// Bulut yerine sahte bagimliliklar: Cosmos DB (bellekte), S3 presign, Entra ID dogrulamasi.
const ALICE = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const BOB = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
const PHOTO = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
const SECRET = 'test-callback-secret';
const NOW = new Date('2026-12-09T10:00:00.000Z');

function fakeCosmos(initial = []) {
  const docs = new Map(initial.map((d) => [`${d.userId}/${d.id}`, structuredClone(d)]));
  const queries = [];
  return {
    docs,
    queries,
    container: {
      items: {
        create: async (doc) => {
          docs.set(`${doc.userId}/${doc.id}`, structuredClone(doc));
          return { resource: doc };
        },
        query: (spec, options) => {
          queries.push({ spec, options });
          return {
            // Gercek Cosmos DB gibi: sadece istenen partition'daki kayitlar
            fetchAll: async () => ({
              resources: [...docs.values()]
                .filter((d) => d.userId === options.partitionKey)
                .sort((a, b) => b.createdAt.localeCompare(a.createdAt)),
            }),
          };
        },
      },
      // Gercek SDK'da olmayan kayit icin read() hata atmaz, resource undefined doner
      item: (id, partitionKey) => ({
        read: async () => ({ resource: docs.get(`${partitionKey}/${id}`) }),
        replace: async (doc) => {
          docs.set(`${partitionKey}/${id}`, structuredClone(doc));
          return { resource: doc };
        },
      }),
    },
  };
}

function request({ method = 'GET', headers = {}, body, params = {} } = {}) {
  return {
    method,
    url: 'https://func.example.test/api/test',
    headers: new Headers(headers),
    params,
    json: async () => {
      if (body === undefined) throw new SyntaxError('Unexpected end of JSON input');
      return typeof body === 'string' ? JSON.parse(body) : body;
    },
  };
}

const context = { log() {}, warn() {}, error() {} };

// "Bearer alice" -> ALICE, "Bearer bob" -> BOB, digerleri 401 (gercek JWT dogrulamasi auth.test.js'te)
const authenticate = async (req) => {
  const users = { 'Bearer alice': ALICE, 'Bearer bob': BOB };
  const userId = users[req.headers.get('authorization')];
  if (!userId) throw unauthorized('Missing bearer token');
  return { userId };
};

let cosmos;
let presigned;
let handlers;

function setup(initial = [], { secret = SECRET } = {}) {
  cosmos = fakeCosmos(initial);
  presigned = [];
  handlers = createHandlers({
    authenticate,
    photos: () => cosmos.container,
    presignUpload: async (key, contentType) => {
      presigned.push({ op: 'PUT', key, contentType });
      return `https://s3.example.test/${key}?X-Amz-Signature=put`;
    },
    presignDownload: async (key) => {
      presigned.push({ op: 'GET', key });
      return `https://s3.example.test/${key}?X-Amz-Signature=get`;
    },
    callbackSecret: () => secret,
    newId: () => PHOTO,
    now: () => NOW,
  });
}

const photoDoc = (overrides = {}) => ({
  id: PHOTO,
  userId: ALICE,
  fileName: 'deniz.jpg',
  contentType: 'image/jpeg',
  size: 2048,
  originalKey: `uploads/${ALICE}/${PHOTO}.jpg`,
  thumbnailKey: null,
  status: 'processing',
  createdAt: NOW.toISOString(),
  ...overrides,
});

describe('POST /api/photos/upload-url', () => {
  beforeEach(() => setup());

  it('token yoksa 401 doner ve hicbir sey yazmaz', async () => {
    const res = await handlers.createUploadUrl(request({ method: 'POST', body: {} }), context);
    assert.equal(res.status, 401);
    assert.equal(cosmos.docs.size, 0);
    assert.equal(presigned.length, 0);
  });

  it('gecersiz govdede 400 doner', async () => {
    const res = await handlers.createUploadUrl(
      request({ method: 'POST', headers: { authorization: 'Bearer alice' }, body: { fileName: 'a.gif', contentType: 'image/gif', size: 10 } }),
      context,
    );
    assert.equal(res.status, 400);
    assert.equal(cosmos.docs.size, 0);
  });

  it('bozuk JSON govdede 400 doner', async () => {
    const res = await handlers.createUploadUrl(
      request({ method: 'POST', headers: { authorization: 'Bearer alice' }, body: '{bozuk' }),
      context,
    );
    assert.equal(res.status, 400);
  });

  it('gecerli istekte "processing" kaydi yazar ve presigned PUT URL doner', async () => {
    const res = await handlers.createUploadUrl(
      request({
        method: 'POST',
        headers: { authorization: 'Bearer alice' },
        body: { fileName: 'deniz.jpg', contentType: 'image/jpeg', size: 2048 },
      }),
      context,
    );

    assert.equal(res.status, 201);
    assert.equal(res.jsonBody.id, PHOTO);
    assert.equal(res.jsonBody.contentType, 'image/jpeg');
    assert.match(res.jsonBody.uploadUrl, new RegExp(`uploads/${ALICE}/${PHOTO}\\.jpg`));
    assert.deepEqual(cosmos.docs.get(`${ALICE}/${PHOTO}`), photoDoc());
    assert.deepEqual(presigned, [{ op: 'PUT', key: `uploads/${ALICE}/${PHOTO}.jpg`, contentType: 'image/jpeg' }]);
  });
});

describe('GET /api/photos', () => {
  it('token yoksa 401 doner', async () => {
    setup([photoDoc()]);
    const res = await handlers.listPhotos(request(), context);
    assert.equal(res.status, 401);
  });

  it('sadece oturum acan kullanicinin fotograflarini doner', async () => {
    setup([photoDoc(), photoDoc({ id: 'dddddddd-dddd-4ddd-8ddd-dddddddddddd', userId: BOB, fileName: 'bob.png' })]);

    const res = await handlers.listPhotos(request({ headers: { authorization: 'Bearer alice' } }), context);

    assert.equal(res.status, 200);
    assert.deepEqual(res.jsonBody.photos.map((p) => p.fileName), ['deniz.jpg']);
    // Sorgu hem parametre hem partition key ile kullaniciya sinirli
    assert.deepEqual(cosmos.queries[0].options, { partitionKey: ALICE });
    assert.deepEqual(cosmos.queries[0].spec.parameters, [{ name: '@userId', value: ALICE }]);
  });

  it('isleniyor durumunda URL vermez, hazir olunca thumbnail ve orijinal URL verir', async () => {
    const readyId = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee';
    setup([
      photoDoc(),
      photoDoc({
        id: readyId,
        status: 'ready',
        thumbnailKey: `thumbnails/${ALICE}/${readyId}.jpg`,
        originalKey: `uploads/${ALICE}/${readyId}.jpg`,
        width: 400,
        height: 300,
        createdAt: '2026-12-09T11:00:00.000Z',
      }),
    ]);

    const { jsonBody } = await handlers.listPhotos(request({ headers: { authorization: 'Bearer alice' } }), context);
    const [ready, processing] = jsonBody.photos; // en yeni once

    assert.equal(ready.status, 'ready');
    assert.match(ready.thumbnailUrl, /thumbnails\/.*X-Amz-Signature=get/);
    assert.match(ready.originalUrl, /uploads\/.*X-Amz-Signature=get/);
    assert.equal(ready.width, 400);
    assert.equal(processing.status, 'processing');
    assert.equal(processing.thumbnailUrl, null);
    assert.equal(processing.originalUrl, null);
    // Ic alanlar (S3 anahtarlari, userId) istemciye sizmaz
    assert.equal('originalKey' in ready, false);
    assert.equal('userId' in ready, false);
  });
});

describe('POST /api/photos/{id}/processed (Lambda callback)', () => {
  const readyBody = { userId: ALICE, status: 'ready', thumbnailKey: `thumbnails/${ALICE}/${PHOTO}.jpg`, width: 400, height: 300 };
  const callback = (headers, body = readyBody, id = PHOTO) =>
    handlers.markProcessed(request({ method: 'POST', headers, body, params: { id } }), context);

  it('sir yoksa veya yanlissa 401 doner ve kaydi degistirmez', async () => {
    setup([photoDoc()]);
    assert.equal((await callback({})).status, 401);
    assert.equal((await callback({ 'x-callback-secret': 'yanlis' })).status, 401);
    assert.equal(cosmos.docs.get(`${ALICE}/${PHOTO}`).status, 'processing');
  });

  it('Key Vault referansi cozulemediyse (beklenen sir bos) her istegi reddeder', async () => {
    setup([photoDoc()], { secret: undefined });
    assert.equal((await callback({ 'x-callback-secret': '' })).status, 401);
  });

  it('bilinmeyen fotograf icin 404 doner', async () => {
    setup([]);
    assert.equal((await callback({ 'x-callback-secret': SECRET })).status, 404);
  });

  it('gecersiz govdede 400 doner', async () => {
    setup([photoDoc()]);
    const res = await callback({ 'x-callback-secret': SECRET }, { ...readyBody, thumbnailKey: 'thumbnails/baska.jpg' });
    assert.equal(res.status, 400);
  });

  it('ready bildirimiyle kaydi gunceller', async () => {
    setup([photoDoc()]);
    const res = await callback({ 'x-callback-secret': SECRET });

    assert.equal(res.status, 204);
    const doc = cosmos.docs.get(`${ALICE}/${PHOTO}`);
    assert.equal(doc.status, 'ready');
    assert.equal(doc.thumbnailKey, `thumbnails/${ALICE}/${PHOTO}.jpg`);
    assert.equal(doc.width, 400);
    assert.equal(doc.userId, ALICE);
    assert.equal(doc.fileName, 'deniz.jpg'); // diger alanlar korunur
    assert.equal(doc.processedAt, NOW.toISOString());
  });

  it('failed bildirimiyle kaydi hata olarak isaretler', async () => {
    setup([photoDoc()]);
    const res = await callback({ 'x-callback-secret': SECRET }, { userId: ALICE, status: 'failed', error: 'bozuk dosya' });

    assert.equal(res.status, 204);
    const doc = cosmos.docs.get(`${ALICE}/${PHOTO}`);
    assert.equal(doc.status, 'failed');
    assert.equal(doc.error, 'bozuk dosya');
  });

  it('baska kullanicinin partition\'indaki kaydi bulamaz', async () => {
    setup([photoDoc()]);
    const res = await callback({ 'x-callback-secret': SECRET }, { ...readyBody, userId: BOB, thumbnailKey: `thumbnails/${BOB}/${PHOTO}.jpg` });
    assert.equal(res.status, 404);
    assert.equal(cosmos.docs.get(`${ALICE}/${PHOTO}`).status, 'processing');
  });
});

describe('beklenmeyen hatalar', () => {
  it('veritabani hatasinda 500 doner ve ayrinti sizdirmaz', async () => {
    const errors = [];
    handlers = createHandlers({
      authenticate,
      photos: () => ({
        items: {
          create: async () => {
            throw new Error('connection string: AccountKey=gizli');
          },
        },
      }),
      presignUpload: async () => 'x',
      presignDownload: async () => 'x',
      callbackSecret: () => SECRET,
    });
    const res = await handlers.createUploadUrl(
      request({ method: 'POST', headers: { authorization: 'Bearer alice' }, body: { fileName: 'a.png', contentType: 'image/png', size: 5 } }),
      { ...context, error: (e) => errors.push(e) },
    );
    assert.equal(res.status, 500);
    assert.deepEqual(res.jsonBody, { error: 'Internal server error' });
    assert.equal(errors.length, 1);
  });
});

describe('GET /api/health', () => {
  it('200 ok doner', async () => {
    setup();
    assert.deepEqual(await handlers.health(), { status: 200, jsonBody: { status: 'ok' } });
  });
});
