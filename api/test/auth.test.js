import assert from 'node:assert/strict';
import { before, describe, it } from 'node:test';
import { SignJWT, createLocalJWKSet, exportJWK, generateKeyPair } from 'jose';
import { isValidCallbackSecret, verifyAccessToken } from '../src/lib/auth.js';

const tenantId = '11111111-1111-1111-1111-111111111111';
const clientId = '22222222-2222-2222-2222-222222222222';
const userId = '33333333-3333-3333-3333-333333333333';
const requiredScope = 'access_as_user';

let privateKey;
let otherPrivateKey;
let keySet;

before(async () => {
  // Dogrulama yalnizca privateKey'in esinin bulundugu yerel JWKS'e guvenir (Entra JWKS yerine)
  const pair = await generateKeyPair('RS256', { extractable: true });
  privateKey = pair.privateKey;
  ({ privateKey: otherPrivateKey } = await generateKeyPair('RS256'));
  const jwk = { ...(await exportJWK(pair.publicKey)), kid: 'test-key', alg: 'RS256' };
  keySet = createLocalJWKSet({ keys: [jwk] });
});

function token(claims = {}, { key = privateKey, expiresIn = '10m' } = {}) {
  return new SignJWT({ scp: requiredScope, oid: userId, name: 'Test Kullanici', ...claims })
    .setProtectedHeader({ alg: 'RS256', kid: 'test-key' })
    .setIssuer(`https://login.microsoftonline.com/${tenantId}/v2.0`)
    .setAudience(clientId)
    .setIssuedAt()
    .setExpirationTime(expiresIn)
    .sign(key);
}

const verify = (header) => verifyAccessToken(header, { tenantId, clientId, requiredScope, keySet });

describe('verifyAccessToken', () => {
  it('gecerli token icin kullaniciyi dondurur', async () => {
    const user = await verify(`Bearer ${await token()}`);
    assert.deepEqual(user, { userId, name: 'Test Kullanici' });
  });

  it('header yoksa 401', async () => {
    await assert.rejects(verify(undefined), { status: 401 });
    await assert.rejects(verify('Basic abc'), { status: 401 });
  });

  it('baska anahtarla imzalanmis token 401', async () => {
    await assert.rejects(verify(`Bearer ${await token({}, { key: otherPrivateKey })}`), { status: 401 });
  });

  it('suresi dolmus token 401', async () => {
    const expired = await token({}, { expiresIn: Math.floor(Date.now() / 1000) - 3600 });
    await assert.rejects(verify(`Bearer ${expired}`), { status: 401 });
  });

  it('yanlis audience 401', async () => {
    const t = await new SignJWT({ scp: requiredScope, oid: userId })
      .setProtectedHeader({ alg: 'RS256', kid: 'test-key' })
      .setIssuer(`https://login.microsoftonline.com/${tenantId}/v2.0`)
      .setAudience('baska-uygulama')
      .setExpirationTime('10m')
      .sign(privateKey);
    await assert.rejects(verify(`Bearer ${t}`), { status: 401 });
  });

  it('yanlis issuer (baska tenant) 401', async () => {
    const t = await new SignJWT({ scp: requiredScope, oid: userId })
      .setProtectedHeader({ alg: 'RS256', kid: 'test-key' })
      .setIssuer('https://login.microsoftonline.com/common/v2.0')
      .setAudience(clientId)
      .setExpirationTime('10m')
      .sign(privateKey);
    await assert.rejects(verify(`Bearer ${t}`), { status: 401 });
  });

  it('gerekli scope yoksa 403', async () => {
    await assert.rejects(verify(`Bearer ${await token({ scp: 'User.Read' })}`), { status: 403 });
  });
});

describe('isValidCallbackSecret', () => {
  it('ayni sir dogru', () => assert.equal(isValidCallbackSecret('abc123', 'abc123'), true));
  it('farkli sir yanlis', () => assert.equal(isValidCallbackSecret('abc124', 'abc123'), false));
  it('farkli uzunluk yanlis', () => assert.equal(isValidCallbackSecret('abc', 'abc123'), false));
  it('eksik header yanlis', () => assert.equal(isValidCallbackSecret(null, 'abc123'), false));
  it('tanimsiz beklenen sir yanlis', () => assert.equal(isValidCallbackSecret('', ''), false));
});
