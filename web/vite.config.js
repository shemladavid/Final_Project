import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

// https://vite.dev/config/
export default defineConfig({
  plugins: [react()],
  // Read .env from the repo root (one shared .env/.env.example for the whole project).
  envDir: '../',
})
