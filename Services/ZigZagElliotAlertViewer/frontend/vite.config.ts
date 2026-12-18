import { allowedNodeEnvironmentFlags } from "node:process";
import react from "@vitejs/plugin-react";
import { defineConfig } from "vitest/config";

// Let jsdom own localStorage and sessionStorage in Vitest workers.
const testExecArgv: string[] = [];
if (allowedNodeEnvironmentFlags.has("--no-experimental-webstorage")) {
  testExecArgv.push("--no-experimental-webstorage");
}

export default defineConfig({
  base: "/react/",
  html: {
    cspNonce: "__CSP_NONCE__",
  },
  plugins: [react()],
  build: {
    emptyOutDir: true,
    outDir: "../static/react",
    sourcemap: false,
  },
  server: {
    host: "127.0.0.1",
    port: 5173,
    strictPort: true,
    proxy: {
      "/api": {
        target: "http://127.0.0.1:5187",
        changeOrigin: true,
      },
      "/styles.css": {
        target: "http://127.0.0.1:5187",
        changeOrigin: true,
      },
    },
  },
  test: {
    environment: "jsdom",
    execArgv: testExecArgv,
    globals: true,
    setupFiles: ["./src/test/setup.ts"],
  },
});
