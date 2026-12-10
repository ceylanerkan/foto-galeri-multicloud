import { InteractionRequiredAuthError, PublicClientApplication } from '@azure/msal-browser';
import { config } from './config.js';

const loginRequest = { scopes: [config.apiScope] };

let msal;

function client() {
  msal ??= new PublicClientApplication({
    auth: {
      clientId: config.spaClientId,
      authority: `https://login.microsoftonline.com/${config.tenantId}`,
      redirectUri: `${window.location.origin}/`,
      postLogoutRedirectUri: `${window.location.origin}/`,
    },
    cache: { cacheLocation: 'sessionStorage' },
  });
  return msal;
}

/** Sayfa acilisinda cagrilir: Entra ID'den donen yonlendirmeyi isler. */
export async function initAuth() {
  const app = client();
  await app.initialize();
  const result = await app.handleRedirectPromise();
  if (result?.account) {
    app.setActiveAccount(result.account);
  } else if (!app.getActiveAccount()) {
    const [account] = app.getAllAccounts();
    if (account) app.setActiveAccount(account);
  }
  return { account: app.getActiveAccount(), justSignedIn: Boolean(result?.account) };
}

export const login = () => client().loginRedirect(loginRequest);

export const logout = () => client().logoutRedirect({ account: client().getActiveAccount() });

/** API icin access token (aud = API, scp = access_as_user). Gerekirse yeniden giris ister. */
export async function getApiToken() {
  const app = client();
  try {
    const result = await app.acquireTokenSilent({ ...loginRequest, account: app.getActiveAccount() });
    return result.accessToken;
  } catch (err) {
    if (err instanceof InteractionRequiredAuthError) {
      await app.acquireTokenRedirect(loginRequest);
    }
    throw err;
  }
}
