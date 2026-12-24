import React, { useEffect, useState } from "react";
import { buildHl7, randomCase, randomValue } from "./hl7.js";
import { loadState, getJson } from "./fhir.js";

// Segment/field positions (1-based field, 1-based component) that come from the form
const FROM_FORM = {
  PID: [[3, 1, "MRN"], [5, 1, "Family"], [5, 2, "Given"]],
  OBR: [[2, 1, "Filler order (placer number)"], [3, 1, "Filler order"]],
  OBX: [[5, 1, "Potassium"]],
};

/** Renders the HL7 message with the fields that come from the form highlighted. */
function Hl7View({ text }) {
  const lines = text.replace(/\r/g, "").split("\n").filter(Boolean);
  return (
    <pre className="hl7">
      {lines.map((line, li) => {
        const seg = line.slice(0, 3);
        if (seg === "NTE") {
          return <div key={li}><mark className="seg-NTE" title="Checkbox: simulate a lost confirmation">{line}</mark></div>;
        }
        const marks = FROM_FORM[seg] || [];
        const fields = line.split("|");
        return (
          <div key={li}>
            {fields.map((f, fi) => {
              // after split("|"), field n of PID/OBR/OBX sits at index n
              const comps = f.split("^");
              const out = comps.map((comp, ci) => {
                const m = marks.find(([fn, cn]) => fn === fi && cn === ci + 1);
                return (
                  <React.Fragment key={ci}>
                    {ci > 0 && "^"}
                    {m ? <mark className={`seg-${seg}`} title={`From the form: ${m[2]}`}>{comp}</mark> : comp}
                  </React.Fragment>
                );
              });
              return <React.Fragment key={fi}>{fi > 0 && "|"}{out}</React.Fragment>;
            })}
          </div>
        );
      })}
    </pre>
  );
}

const Field = ({ label, value, onChange, width, seg }) => (
  <label className="field" style={{ width }}>
    <span>{label}</span>
    <input className={seg ? `seg-${seg}` : ""} value={value} onChange={(e) => onChange(e.target.value)} />
  </label>
);

export default function App() {
  const [c, setC] = useState(randomCase());
  const [lost, setLost] = useState(false);
  const [log, setLog] = useState([]);
  const [state, setState] = useState(null);
  const [busy, setBusy] = useState(false);
  const [preview, setPreview] = useState("");
  const [viewer, setViewer] = useState(null);
  const [expanded, setExpanded] = useState(false);

  // Esc leaves the enlarged view
  useEffect(() => {
    const onKey = (e) => e.key === "Escape" && setExpanded(false);
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);

  async function view(title, path) {
    setViewer({ title, text: "Loading…" });
    try {
      setViewer({ title, text: JSON.stringify(await getJson(path), null, 2) });
    } catch (e) {
      setViewer({ title, text: String(e) });
    }
  }

  const set = (k) => (v) => setC((o) => ({ ...o, [k]: v }));

  async function refresh(current = c) {
    try {
      setState(await loadState(current));
    } catch (e) {
      setState({ error: String(e) });
    }
  }

  async function send(label, kind, caseData, lostReply) {
    setBusy(true);
    const hl7 = buildHl7(caseData, kind, { lostReply });
    setPreview(hl7);
    try {
      const r = await fetch("/demo/api/send", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ hl7 }) });
      const body = await r.json();
      setLog((l) => [{ at: new Date(), kind, caseData, lostReply, label, status: body.status || body.error, codes: (body.codes || []).join(" then "), session: body.sessionId }, ...l]);
    } catch (e) {
      setLog((l) => [{ at: new Date(), label, status: "error", codes: String(e) }, ...l]);
    }
    await new Promise((res) => setTimeout(res, 800));
    await refresh(caseData);
    setBusy(false);
  }

  const newCase = () => {
    setC(randomCase());
    setLog([]);
    setState(null);
    setPreview("");
    setViewer(null);
  };

  const lastOriginal = log.find((l) => l.kind === "F" && l.status !== "error");
  const lastCorrection = log.find((l) => l.kind === "C" && l.status !== "error");
  const corrected = log.some((l) => l.kind === "C" && l.status === "AA");

  const correct = () => {
    const corrected = { ...c, value: randomValue() };
    setC(corrected);
    send(`Correction (${corrected.value})`, "C", corrected, lost);
  };

  return (
    <div className={viewer ? "layout with-side" : "layout"}>
    <main>
      <h1>HL7 v2 → FHIR R4: replay &amp; correction</h1>
      <p className="hint">
        Send a random potassium result over MLLP, replay it, then correct it. Open the{" "}
        <button className="link" onClick={() => setViewer({ title: "Message Viewer", src: "/csp/healthshare/demo/EnsPortal.MessageViewer.zen?$NAMESPACE=DEMO" })}>
          Visual Trace
        </button>{" "}
        to see the HL7 input and the FHIR resources it was transformed into (opens on the right).
      </p>

      <section className="card">
        <h2>1. Lab result (random data, editable)</h2>
        <div className="row">
          <Field label="MRN (PID-3.1)" value={c.mrn} onChange={set("mrn")} width="9rem" seg="PID" />
          <Field label="Family" value={c.family} onChange={set("family")} width="10rem" seg="PID" />
          <Field label="Given" value={c.given} onChange={set("given")} width="10rem" seg="PID" />
          <Field label="Filler order (OBR-3.1)" value={c.order} onChange={set("order")} width="11rem" seg="OBR" />
          <Field label="Potassium mmol/L" value={c.value} onChange={set("value")} width="9rem" seg="OBX" />
          <button onClick={newCase} disabled={busy}>Randomize</button>
        </div>
        <label className="check">
          <input type="checkbox" checked={lost} onChange={(e) => setLost(e.target.checked)} /> Simulate a lost FHIR confirmation (the server commits, the sender gets an AE)
        </label>
      </section>

      <section className="card">
        <h2>2. Send</h2>
        <div className="row">
          <button disabled={busy} onClick={() => send(`Original (${c.value})${lost ? " (lost reply)" : ""}`, "F", c, lost)}>Send original</button>
          <button disabled={busy} onClick={() => { const o = lastOriginal ? lastOriginal.caseData : c; send(`Replay of original (${o.value})`, "F", o, false); }}>Replay original</button>
          <button disabled={busy || corrected} onClick={correct}
            title={corrected ? "The demo accepts one correction per result: click Randomize for a new result" : ""}>Send correction (new random value)</button>
          <button disabled={busy || !lastCorrection} onClick={() => send(`Replay of correction (${lastCorrection.caseData.value})`, "C", lastCorrection.caseData, false)}
            title="Send the last correction again, unchanged: the result must not change">Replay correction</button>
          <button className="ghost" disabled={busy} onClick={() => refresh()}>Refresh FHIR</button>
        </div>
        <table className="log">
          <thead><tr><th></th><th>Time</th><th>Delivery</th><th>Final ACK</th><th>ACK sequence</th></tr></thead>
          <tbody>
            {log.map((l, i) => (
              <tr key={i}>
                <td className="icon">{l.session ? (
                  <button className="icon-btn" title={`Open Visual Trace #${l.session}`} aria-label={`Open Visual Trace #${l.session}`}
                    onClick={() => setViewer({ title: `Visual Trace #${l.session}`, src: `/csp/healthshare/demo/EnsPortal.VisualTrace.zen?SESSIONID=${l.session}&$NAMESPACE=DEMO` })}>
                    <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><circle cx="10" cy="10" r="6" /><line x1="15" y1="15" x2="21" y2="21" /></svg>
                  </button>
                ) : null}</td>
                <td className="time">{l.at.toLocaleTimeString("fr-FR")}</td><td>{l.label}</td><td className={l.status === "AA" ? "ok" : "bad"}>{l.status}</td><td>{l.codes}
                  {l.status === "AE" && l.lostReply && (
                    <button className="resend" disabled={busy} title="The sender got an AE although FHIR may have committed: send the same message again, the result must not change"
                      onClick={() => send(`Resend ${l.kind === "C" ? "correction" : "original"} (${l.caseData.value})`, l.kind, l.caseData, false)}>Resend</button>
                  )}</td></tr>
            ))}
          </tbody>
        </table>
        {preview && (
          <>
            <p className="hint">HL7 v2 message sent. Highlighted values come from the form, same color: <mark className="seg-PID">PID</mark> patient, <mark className="seg-OBR">OBR</mark> order, <mark className="seg-OBX">OBX</mark> result. The rest is fixed by the demo.</p>
            <Hl7View text={preview} />
          </>
        )}
      </section>

      <section className="card">
        <h2>3. Result in the FHIR repository</h2>
        {!state && <p className="hint">Send a message to see the resources.</p>}
        {state?.error && <p className="bad">{state.error}</p>}
        {state && !state.error && (
          <>
            <p>
              Matches for these identifiers: <b>{state.matches.observations}</b> Observation, <b>{state.matches.reports}</b> DiagnosticReport
              {state.patient && <> · Patient <b>{state.patient.id}</b> ({state.patient.name?.[0]?.family})</>}
            </p>
            <table className="log">
              <thead><tr><th>Resource</th><th>id</th><th>version</th><th>status</th><th>value</th><th>links</th></tr></thead>
              <tbody>
                {state.obs && (
                  <tr>
                    <td>Observation</td><td>{state.obs.id}</td><td>{state.obs.meta.versionId}</td><td>{state.obs.status}</td>
                    <td>{state.obs.valueQuantity?.value} {state.obs.valueQuantity?.unit}</td>
                    <td><button className="link" onClick={() => view(`Observation/${state.obs.id}`, `Observation/${state.obs.id}`)}>GET</button> · <button className="link" onClick={() => view(`Observation/${state.obs.id}/_history`, `Observation/${state.obs.id}/_history`)}>history</button></td>
                  </tr>
                )}
                {state.rep && (
                  <tr>
                    <td>DiagnosticReport</td><td>{state.rep.id}</td><td>{state.rep.meta.versionId}</td><td>{state.rep.status}</td>
                    <td>→ {state.rep.result?.[0]?.reference}</td>
                    <td><button className="link" onClick={() => view(`DiagnosticReport/${state.rep.id}`, `DiagnosticReport/${state.rep.id}`)}>GET</button> · <button className="link" onClick={() => view(`DiagnosticReport/${state.rep.id}/_history`, `DiagnosticReport/${state.rep.id}/_history`)}>history</button></td>
                  </tr>
                )}
              </tbody>
            </table>
            {state.patient && (
              <p className="hint">
                <button className="link" onClick={() => view(`Patient/${state.patient.id}`, `Patient/${state.patient.id}`)}>View Patient</button>
              </p>
            )}
            {state.history.length > 0 && (
              <p className="hint">
                Observation history: {state.history.map((h) => `v${h.meta.versionId} ${h.status} ${h.valueQuantity?.value}`).join("  →  ")}
              </p>
            )}
          </>
        )}
      </section>
    </main>
    {viewer && (
      <aside className={expanded ? "side expanded" : "side"}>
        <div className="viewer">
          <div className="viewer-head">
            <b>{viewer.src ? viewer.title : `GET /fhir/r4/${viewer.title}`}</b>
            <span className="viewer-actions">
              <button className="ghost" onClick={() => setExpanded((x) => !x)} title={expanded ? "Back to the side panel (Esc)" : "Enlarge to the full window"}>
                {expanded ? "⤡ Reduce" : "⤢ Enlarge"}
              </button>
              <button className="ghost" onClick={() => { setViewer(null); setExpanded(false); }}>Close</button>
            </span>
          </div>
          {viewer.src ? (
            <iframe className="trace" title={viewer.title} src={viewer.src} />
          ) : (
            <pre className="hl7">{viewer.text}</pre>
          )}
        </div>
      </aside>
    )}
    </div>
  );
}
