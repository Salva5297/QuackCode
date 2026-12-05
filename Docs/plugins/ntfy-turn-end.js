// Sends a push to an ntfy topic when an OpenCode turn ends, from the computer
// that runs `opencode serve`. The phone gets it through the ntfy app, with the
// OpenCode app closed, and it covers every session, including the ones started
// on another device.
//
// Setup: copy this file into ~/.config/opencode/plugins/ and export
//   OPENCODE_NTFY_TOPIC   a hard-to-guess topic (the topic is the only secret)
//   OPENCODE_NTFY_SERVER  optional, defaults to https://ntfy.sh
// Without OPENCODE_NTFY_TOPIC the plugin does nothing.

const TOPIC = process.env.OPENCODE_NTFY_TOPIC || "";
const SERVER = (process.env.OPENCODE_NTFY_SERVER || "https://ntfy.sh").replace(/\/+$/, "");

// Turn-end events the server may send: the idle one and the execution outcomes.
const ENDED = new Set([
  "session.idle",
  "session.execution.succeeded",
  "session.execution.failed",
  "session.execution.interrupted",
]);

// Several events can announce the same end: one notification per session in
// a short window.
const lastSent = new Map();

function sessionIDOf(event) {
  const props = event?.properties ?? {};
  return props.sessionID ?? props.data?.sessionID ?? props.info?.id ?? null;
}

async function announce(sessionID, type) {
  const now = Date.now();
  if (now - (lastSent.get(sessionID) ?? 0) < 2000) return;
  lastSent.set(sessionID, now);

  const failed = type === "session.execution.failed";
  const stopped = type === "session.execution.interrupted";
  await fetch(`${SERVER}/${TOPIC}`, {
    method: "POST",
    headers: {
      Title: failed ? "OpenCode: turn failed" : stopped ? "OpenCode: turn stopped" : "OpenCode: turn finished",
      Tags: failed ? "warning" : stopped ? "stop_sign" : "white_check_mark",
      Priority: failed ? "high" : "default",
    },
    body: `Sesion ${sessionID}`,
  }).catch(() => {});
}

export default async () => ({
  event: async ({ event }) => {
    if (!TOPIC || !event?.type) return;
    const sessionID = sessionIDOf(event);
    if (!sessionID) return;

    if (ENDED.has(event.type)) {
      await announce(sessionID, event.type);
      return;
    }
    // Idle reported as a status change.
    const status = event.properties?.status;
    const statusType = typeof status === "string" ? status : status?.type;
    if (event.type === "session.status" && statusType === "idle") {
      await announce(sessionID, "session.idle");
    }
  },
});
