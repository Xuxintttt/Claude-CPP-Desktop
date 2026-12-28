import { fileURLToPath } from "node:url";
import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
export default defineConfig({
  plugins: [react(), {
    name: "illustrated-controls",
    enforce: "pre",
    resolveId(id, from) {
      if (id === "lucide-react" && from?.replaceAll("\\", "/").includes("/ui/src/") && !from.endsWith("print-icons.jsx")) {
        return fileURLToPath(new URL("./src/print-icons.jsx", import.meta.url)).replaceAll("\\", "/");
      }
    },
  }],
  base: "/",
  build: {
    outDir: "../internal/desktopclient/web",
    emptyOutDir: true,
    rolldownOptions: { input: { desktop: "index.html", mobile: "mobile.html" } },
  },
  server: { proxy: { "/api": { target: "http://localhost:17777", ws: true } } },
});
