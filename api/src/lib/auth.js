import { timingSafeEqual } from 'node:crypto';
import { createRemoteJWKSet, jwtVerify } from 'jose';
import { forbidden, unauthorized } from './errors.js';

const jwksCache = new Map();

/** Kiracinin (tenant) imza anahtarlari; jose anahtarlari onbellekte tutar ve gerektiginde yeniler. */
function tenantKeySet(tenantId) {
  if (!jwksCache.has(tenantId)) {
    const url = new URL(`https://login.microsoftonline.com/${tenantId}/discovery/v2.0/keys`);
    jwksCache.set(tenantId, createRemoteJWKSet(url));
  }
  return jwksCache.get(tenantId);
}

/**
 * Microsoft Entra ID v2 access token'ini dogrular: imza (JWKS), issuer, audience, sure ve scope.
 * @returns {{ userId: string, name?: string }}
 */
export async function verifyAccessToken(authorizationHeader, { tenantId, clientId, requiredScope, keySet }) {
  const match = /^Bearer\s+(\S+)$/i.exec(authorizationHeader ?? '');
  if (!match) throw unauthorized('Missing bearer token');

  let payload;
  try {
    ({ payload } = await jwtVerify(match[1], keySet ?? tenantKeySet(tenantId), {
      issuer: `https://login.microsoftonline.com/${tenantId}/v2.0`,
      audience: [clientId, `api://${clientId}`],
      algorithms: ['RS256'],
      clockTolerance: 60,
    }));
  } catch (err) {
    throw unauthorized(`Invalid token (${err.code ?? 'ERR_JWT_INVALID'})`);
  }

  const scopes = typeof payload.scp === 'string' ? payload.scp.split(' ') : [];
  if (!scopes.includes(requiredScope)) throw forbidden('Missing required scope');
  if (typeof payload.oid !== 'string') throw unauthorized('Token has no user object id');

  return { userId: payload.oid, name: payload.name };
}

/** Lambda callback'indeki ortak sirri sabit zamanli karsilastirir. */
export function isValidCallbackSecret(received, expected) {
  if (typeof received !== 'string' || typeof expected !== 'string' || expected.length === 0) return false;
  const a = Buffer.from(received);
  const b = Buffer.from(expected);
  return a.length === b.length && timingSafeEqual(a, b);
}
