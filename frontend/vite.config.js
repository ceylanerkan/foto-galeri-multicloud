import { defineConfig } from 'vite';

export default defineConfig({
  server: { port: 5173, strictPort: true }, // Entra redirect URI ve S3 CORS bu porta gore ayarli
  build: { sourcemap: false },
});
