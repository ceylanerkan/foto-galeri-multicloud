import { config } from './config.js';

/** Google Analytics 4 (gtag.js). Olcum kimligi secret degildir. */
export function initAnalytics() {
  const id = config.gaMeasurementId;
  if (!id) return;

  window.dataLayer = window.dataLayer || [];
  window.gtag = function gtag() {
    // gtag, dizi degil "arguments" nesnesi bekler
    window.dataLayer.push(arguments);
  };
  window.gtag('js', new Date());
  window.gtag('config', id);

  const script = document.createElement('script');
  script.async = true;
  script.src = `https://www.googletagmanager.com/gtag/js?id=${encodeURIComponent(id)}`;
  document.head.appendChild(script);
}

export function trackEvent(name, params = {}) {
  if (typeof window.gtag === 'function') window.gtag('event', name, params);
}
