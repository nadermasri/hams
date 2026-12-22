// "Still recording?": asked before Hams stops a recording that looks forgotten.
import { api, applyAppearance } from "./api";

export default function QuietPrompt() {
  const minutes = location.hash.split("=")[1];
  document.documentElement.classList.add("overlay-root");
  api.settings().then((s) => applyAppearance(s.appearance));
  return (
    <div className="ov prompt" style={{ ["--ov-alpha" as string]: "0.98" }}>
      <div className="prompt-row">
        <img src="/logo.svg" alt="" />
        <div>
          <b>Still recording?</b>
          <small>Almost nothing was said for {minutes} min. Stopping in a minute.</small>
        </div>
      </div>
      <div className="prompt-row" style={{ justifyContent: "flex-end" }}>
        <button className="btn" onClick={() => api.stop()}>Stop now</button>
        <button className="btn primary" onClick={() => api.keepRecording()}>Keep recording</button>
      </div>
    </div>
  );
}
