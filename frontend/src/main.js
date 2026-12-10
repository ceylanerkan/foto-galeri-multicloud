import './style.css';
import { initAnalytics, trackEvent } from './analytics.js';
import { listPhotos, requestUploadUrl, uploadToS3 } from './api.js';
import { initAuth, login, logout } from './auth.js';
import { missingConfig } from './config.js';

const MAX_BYTES = 10 * 1024 * 1024;
const ALLOWED_TYPES = ['image/jpeg', 'image/png', 'image/webp'];
const POLL_INTERVAL_MS = 3000;
const POLL_LIMIT = 20;

const $ = (id) => document.getElementById(id);
const el = {
  userName: $('user-name'),
  login: $('login-button'),
  logout: $('logout-button'),
  welcome: $('welcome'),
  app: $('app'),
  form: $('upload-form'),
  fileInput: $('file-input'),
  fileLabel: $('file-label'),
  uploadButton: $('upload-button'),
  status: $('status'),
  refresh: $('refresh-button'),
  empty: $('empty'),
  gallery: $('gallery'),
};

let pollTimer;
let pollCount = 0;

function setStatus(message, kind = 'info') {
  el.status.textContent = message;
  el.status.dataset.kind = kind;
}

const dateFormat = new Intl.DateTimeFormat('tr-TR', { dateStyle: 'medium', timeStyle: 'short' });

function renderPhoto(photo) {
  const item = document.createElement('li');
  item.className = `card ${photo.status}`;

  const frame = document.createElement(photo.originalUrl ? 'a' : 'div');
  frame.className = 'frame';
  if (photo.originalUrl) {
    frame.href = photo.originalUrl;
    frame.target = '_blank';
    frame.rel = 'noopener';
    frame.addEventListener('click', () => trackEvent('view_photo', { photo_status: photo.status }));
  }

  if (photo.thumbnailUrl) {
    const img = document.createElement('img');
    img.src = photo.thumbnailUrl;
    img.alt = photo.fileName;
    img.loading = 'lazy';
    frame.append(img);
  } else {
    const placeholder = document.createElement('span');
    placeholder.className = 'placeholder';
    placeholder.textContent = photo.status === 'failed' ? 'İşlenemedi' : 'Küçük resim hazırlanıyor…';
    frame.append(placeholder);
  }

  const caption = document.createElement('div');
  caption.className = 'caption';
  const name = document.createElement('span');
  name.className = 'name';
  name.textContent = photo.fileName; // textContent: kullanici verisi HTML olarak yorumlanmaz
  const meta = document.createElement('span');
  meta.className = 'meta';
  meta.textContent = dateFormat.format(new Date(photo.createdAt));
  const badge = document.createElement('span');
  badge.className = 'badge';
  badge.textContent = { ready: 'Hazır', processing: 'İşleniyor', failed: 'Hata' }[photo.status] ?? photo.status;
  caption.append(name, meta, badge);

  item.append(frame, caption);
  return item;
}

async function refreshGallery() {
  const photos = await listPhotos();
  el.gallery.replaceChildren(...photos.map(renderPhoto));
  el.empty.hidden = photos.length > 0;
  return photos;
}

/** Lambda thumbnail'i uretene kadar listeyi kisa araliklarla yeniler. */
function pollWhileProcessing(photos) {
  clearTimeout(pollTimer);
  if (!photos.some((p) => p.status === 'processing') || pollCount >= POLL_LIMIT) {
    pollCount = 0;
    return;
  }
  pollCount += 1;
  pollTimer = setTimeout(async () => {
    try {
      pollWhileProcessing(await refreshGallery());
    } catch (err) {
      setStatus(err.message, 'error');
    }
  }, POLL_INTERVAL_MS);
}

async function handleUpload(event) {
  event.preventDefault();
  const file = el.fileInput.files[0];
  if (!file) return;
  if (!ALLOWED_TYPES.includes(file.type)) return setStatus('Sadece JPEG, PNG veya WebP yükleyebilirsiniz.', 'error');
  if (file.size > MAX_BYTES) return setStatus('Dosya 10 MB’tan büyük olamaz.', 'error');

  el.uploadButton.disabled = true;
  try {
    setStatus('Yükleme adresi alınıyor (Azure Functions)…');
    const { uploadUrl, contentType } = await requestUploadUrl(file);

    setStatus('Dosya AWS S3’e yükleniyor…');
    await uploadToS3(uploadUrl, file, contentType);

    // GA4 ozel event'i
    trackEvent('upload_photo', {
      file_type: file.type,
      file_size_kb: Math.round(file.size / 1024),
    });

    setStatus('Yüklendi. Küçük resim AWS Lambda’da hazırlanıyor…', 'success');
    el.form.reset();
    el.fileLabel.textContent = 'Fotoğraf seçin (JPEG, PNG, WebP · en fazla 10 MB)';
    pollCount = 0;
    pollWhileProcessing(await refreshGallery());
  } catch (err) {
    setStatus(err.message, 'error');
  } finally {
    el.uploadButton.disabled = false;
  }
}

async function start() {
  initAnalytics();

  const missing = missingConfig();
  if (missing.length > 0) {
    el.welcome.hidden = false;
    setStatus(`Eksik yapılandırma: ${missing.join(', ')}`, 'error');
    el.app.hidden = false;
    el.form.hidden = true;
    return;
  }

  el.login.addEventListener('click', () => login());
  el.logout.addEventListener('click', () => logout());
  el.refresh.addEventListener('click', async () => {
    try {
      pollWhileProcessing(await refreshGallery());
    } catch (err) {
      setStatus(err.message, 'error');
    }
  });
  el.fileInput.addEventListener('change', () => {
    const file = el.fileInput.files[0];
    el.fileLabel.textContent = file ? `${file.name} · ${Math.round(file.size / 1024)} KB` : el.fileLabel.textContent;
  });
  el.form.addEventListener('submit', handleUpload);

  const { account, justSignedIn } = await initAuth();
  if (!account) {
    el.welcome.hidden = false;
    el.login.hidden = false;
    return;
  }

  if (justSignedIn) trackEvent('login', { method: 'Microsoft Entra ID' });
  el.userName.textContent = account.name ?? account.username;
  el.userName.hidden = false;
  el.logout.hidden = false;
  el.app.hidden = false;

  try {
    pollWhileProcessing(await refreshGallery());
  } catch (err) {
    setStatus(err.message, 'error');
  }
}

start().catch((err) => setStatus(err.message, 'error'));
