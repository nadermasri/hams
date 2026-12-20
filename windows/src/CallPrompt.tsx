// "Looks like you're on a call" — a small corner window, hidden from screen sharing.
import { api, applyAppearance } from "./api";

export default function CallPrompt() {
  const app = decodeURIComponent(location.hash.split("=")[1] ?? "a call app");
  document.documentElement.classList.add("overlay-root");
  api.settings().then((s) => applyAppearance(s.appearance));
  return (
    <div className="ov prompt" style={{ ["--ov-alpha" as string]: "0.98" }}>
      <div className="prompt-row">
        <img src="/logo.svg" alt="" />
        <div>
          <b>On a call in {app}?</b>
          <small>Hams can take notes. Let people know you're recording.</small>
        </div>
      </div>
      <div className="prompt-row" style={{ justifyContent: "flex-end" }}>
        <button className="btn" onClick={() => api.closePrompt()}>Not now</button>
        <button className="btn primary" onClick={() => api.recordDetectedCall()}>Take notes</button>
      </div>
    </div>
  );
}
