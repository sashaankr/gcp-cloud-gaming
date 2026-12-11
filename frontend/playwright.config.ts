import { defineConfig } from '@playwright/test'

export default defineConfig({
  testDir: './tests',
  workers: 1,
  use: { baseURL: 'http://127.0.0.1:4174', channel: 'msedge', trace: 'retain-on-failure' },
  webServer: {
    command: 'node tests/server.ts',
    port: 4174,
    reuseExistingServer: false,
  },
})
