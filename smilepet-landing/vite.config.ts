import react from "@vitejs/plugin-react";
import { defineConfig } from "vite";

export default defineConfig({
  // Vite's own choice needs Safari 16.4 or Chrome 111. Browsers before that, for example on
  // iPhones with iOS 15, would skip every rule for small screens.
  build: { target: ["chrome87", "edge88", "firefox78", "safari14"] },
  plugins: [react()],
});
