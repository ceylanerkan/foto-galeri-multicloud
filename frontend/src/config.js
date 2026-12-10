// Derleme zamaninda (Vite) gomulen genel ayarlar. Hicbiri secret degildir.
export const config = {
  tenantId: import.meta.env.VITE_TENANT_ID,
  spaClientId: import.meta.env.VITE_SPA_CLIENT_ID,
  apiScope: import.meta.env.VITE_API_SCOPE,
  apiBaseUrl: (import.meta.env.VITE_API_BASE_URL ?? '').replace(/\/$/, ''),
  gaMeasurementId: import.meta.env.VITE_GA_MEASUREMENT_ID,
};

export function missingConfig() {
  return ['tenantId', 'spaClientId', 'apiScope', 'apiBaseUrl'].filter((key) => !config[key]);
}
