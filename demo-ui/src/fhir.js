// Read-only FHIR calls through the demo proxy (same origin, credentials added by the proxy).
const BASE = "/fhir/r4";
const q = (system, value) => encodeURIComponent(`${system}|${value}`);

export const getJson = (path) => get(path);

async function get(path) {
  const r = await fetch(`${BASE}/${path}`, { headers: { Accept: "application/fhir+json" } });
  if (!r.ok) throw new Error(`HTTP ${r.status}`);
  return r.json();
}

const one = (b) => (b.entry && b.entry.length ? b.entry[0].resource : null);

export async function loadState(c) {
  const [obsB, repB] = await Promise.all([
    get(`Observation?identifier=${q("urn:example:lis:lab-a:observation", `${c.order}-2823-3-1`)}&_count=5`),
    get(`DiagnosticReport?identifier=${q("urn:example:lis:lab-a:report", c.order)}&_count=5`),
  ]);
  const obs = one(obsB);
  const rep = one(repB);
  let patient = null;
  try {
    patient = one(await get(`Patient?identifier=${q("urn:example:demo:mrn", c.mrn)}`));
  } catch {
    /* patient not created yet */
  }
  let history = [];
  if (obs) {
    const h = await get(`Observation/${obs.id}/_history`);
    history = (h.entry || []).map((e) => e.resource);
  }
  return { obs, rep, patient, history, matches: { observations: obsB.total ?? (obsB.entry || []).length, reports: repB.total ?? (repB.entry || []).length } };
}
