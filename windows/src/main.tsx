import React from "react";
import ReactDOM from "react-dom/client";
import App from "./App";
import Overlay from "./Overlay";
import CallPrompt from "./CallPrompt";
import QuietPrompt from "./QuietPrompt";
import "./styles.css";

// One bundle, three windows: the main app, the Copilot overlay and the small prompts.
const hash = location.hash;
const Root = hash.startsWith("#overlay") ? Overlay : hash.startsWith("#prompt-quiet") ? QuietPrompt : hash.startsWith("#prompt") ? CallPrompt : App;

const ready = import.meta.env.DEV && !("__TAURI_INTERNALS__" in window) ? import("./devmock") : Promise.resolve();
ready.then(() => ReactDOM.createRoot(document.getElementById("root") as HTMLElement).render(
  <React.StrictMode>
    <Root />
  </React.StrictMode>,
));
