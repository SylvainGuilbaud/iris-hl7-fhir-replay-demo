import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

// Served by the proxy under /demo/
export default defineConfig({ base: "/demo/", plugins: [react()] });
