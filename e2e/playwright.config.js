import { defineConfig, devices } from '@playwright/test';

// Roda contra o site já compilado (build/web) servido em localhost:8080,
// ligado a um Supabase local descartável. Veja o job "e2e" no CI.
export default defineConfig({
  testDir: './tests',
  timeout: 420_000,
  expect: { timeout: 20_000 },
  fullyParallel: false,
  workers: 1,
  retries: 0,
  reporter: process.env.CI ? [['github'], ['list'], ['html', { open: 'never' }]] : [['list']],
  use: {
    baseURL: process.env.E2E_URL ?? 'http://localhost:8080',
    ...devices['Pixel 7'],
    locale: 'pt-BR',
    timezoneId: 'America/Sao_Paulo',
    trace: 'retain-on-failure',
    screenshot: 'only-on-failure',
  },
  projects: [{ name: 'celular', use: { browserName: 'chromium' } }],
});
