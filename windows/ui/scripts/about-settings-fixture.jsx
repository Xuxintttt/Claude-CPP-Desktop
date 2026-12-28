// The portable build exposes About in its native tray. Exercise the web
// component alone on the local development server without adding an update
// action to the portable build.
import React from "react";
import { createRoot } from "react-dom/client";
import { AboutSettings } from "../src/about-settings.jsx";

export function renderAboutPreview() {
  const container = document.createElement("main");
  container.className = "settings-content";
  Object.assign(container.style, {position: "fixed", inset: 0, zIndex: 1000, background: "var(--paper)"});
  document.body.appendChild(container);
  createRoot(container).render(<AboutSettings />);
}
