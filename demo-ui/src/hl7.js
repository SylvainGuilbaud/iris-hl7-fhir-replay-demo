// Builds the ORU^R01 fixture shape used by the demo (one OBR, one OBX, potassium in mmol/L).
const pick = (a) => a[Math.floor(Math.random() * a.length)];
const pad = (n, w) => String(n).padStart(w, "0");

const FAMILIES = ["Martin", "Bernard", "Dubois", "Moreau", "Laurent", "Simon", "Michel", "Lefebvre", "Garcia", "Roux"];
const GIVEN = ["Alex", "Camille", "Dominique", "Jordan", "Morgan", "Robin", "Sacha", "Taylor", "Andrea", "Charlie"];

export function randomCase() {
  return {
    mrn: "P" + pad(Math.floor(Math.random() * 9000) + 1000, 4),
    family: pick(FAMILIES),
    given: pick(GIVEN),
    order: "F" + pad(Math.floor(Math.random() * 9000) + 1000, 4),
    value: (Math.random() * 3 + 3).toFixed(1), // 3.0 - 6.0 mmol/L
  };
}

export const randomValue = () => (Math.random() * 3 + 3).toFixed(1);

const stamp = (d) =>
  d.getUTCFullYear() + pad(d.getUTCMonth() + 1, 2) + pad(d.getUTCDate(), 2) + pad(d.getUTCHours(), 2) + pad(d.getUTCMinutes(), 2) + pad(d.getUTCSeconds(), 2) + "+0000";

let counter = 0;

/** kind: "F" (original / replay) or "C" (correction). */
export function buildHl7(c, kind, { lostReply = false, controlId } = {}) {
  const now = new Date();
  const collected = stamp(new Date(now.getTime() - 5 * 60000));
  const reported = stamp(now);
  const id = controlId || `MSG-${pad(++counter, 3)}-${Math.random().toString(36).slice(2, 6).toUpperCase()}`;
  const lines = [
    `MSH|^~\\&|LIS|LAB-A|IRISHEALTH|DEMO|${reported}||ORU^R01^ORU_R01|${id}|P|2.5.1`,
    `PID|1||${c.mrn}^^^DEMO-MRN^MR||${c.family}^${c.given}`,
    `OBR|1|P${c.order.slice(1)}^EHR|${c.order}^LIS|2823-3^Potassium^LN|||${collected}|||||||||||||||${reported}|||${kind}`,
    `OBX|1|NM|2823-3^Potassium^LN|1|${c.value}|mmol/L^millimole per liter^UCUM|||||${kind}`,
  ];
  if (lostReply) lines.push("NTE|1||SIMULATE-LOST-REPLY");
  return lines.join("\r\n") + "\r\n";
}
