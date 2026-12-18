"use strict";

const $ = id => document.getElementById(id);
const text = (id, value) => { $(id).textContent = value; };
const num = n => n.toLocaleString("en-US");
const modes = {
  WINDOW: "Random active window", TRIAL: "Full trial", RI: "Random interval",
  CRF: "Cued continuous reinforcement", IMMEDIATE: "Immediate reward",
  OMISSION: "Omission", VI: "Variable interval"
};
const levers = { LEVER1: "Lever 1 active", LEVER2: "Lever 2 active", BOTH: "Both levers active" };
const states = { setup: "Setup", started: "Started", stopped: "Stopped", error: "Error" };
const batched = mode => ["TRIAL", "WINDOW", "RI", "CRF"].includes(mode);
const unitOf = mode => ({ IMMEDIATE: "Press", OMISSION: "Interval", VI: "Cycle", CRF: "Cycle" }[mode] || "Trial");
let data, selected = null, expanded = false, timer, fetching = false;

function elem(name, label) {
  const el = document.createElement(name);
  el.textContent = label;
  return el;
}

function clock(seconds) {
  if (seconds == null) return "—";
  const pad = n => String(n).padStart(2, "0");
  return (seconds >= 3600 ? Math.floor(seconds / 3600) + ":" : "") +
    pad(Math.floor(seconds / 60) % 60) + ":" + pad(seconds % 60);
}

function age(seconds) {
  if (seconds < 60) return seconds + "s ago";
  if (seconds < 3600) return Math.floor(seconds / 60) + "m ago";
  if (seconds < 86400) return Math.floor(seconds / 3600) + "h ago";
  return Math.floor(seconds / 86400) + "d ago";
}

function render(next) {
  const s = next.session;
  const changed = data?.folder !== next.folder || data?.session?.started_at !== s?.started_at;
  if (changed) {
    selected = null;
    expanded = false;
  }
  data = next;
  if (!document.hidden) syncVideo(next.video);
  $("demo").hidden = !data.demo;
  $("empty").hidden = Boolean(s);
  $("dashboard").hidden = !s;
  if (!s) {
    text("emptyTitle", data.source === "waiting" ? "Waiting for serial.log" : "Log unavailable");
    text("emptyText", data.source === "waiting"
      ? "The latest session will appear here as soon as its log is available."
      : data.message);
    return;
  }
  const batch = batched(s.mode);
  const unit = unitOf(s.mode);
  const immediate = s.mode === "IMMEDIATE";
  const [left, right] = s.presses;
  const total = left + right;
  const active = { LEVER1: left, LEVER2: right, BOTH: total }[s.active];
  const quiet = s.state === "started" && data.age >= 120;
  text("subject", data.mouse || "Session");
  text("state", quiet ? "No recent entries" : states[s.state]);
  $("state").className = quiet ? "quiet" : s.state;
  text("task", [modes[s.mode] || "Awaiting task selection", levers[s.active]].filter(Boolean).join(" · "));
  text("last", data.age == null ? "Last entry" : "Last entry " + age(data.age));
  text("date", s.last_at || "Waiting for data");
  const messages = [data.message, s.error, ...s.warnings].filter(Boolean);
  $("warnings").hidden = !messages.length;
  text("warnings", messages.join(" "));

  text("units", immediate ? "Active" : unit + "s");
  text("completed", immediate ? (active == null ? "—" : num(active)) : num(s.completed));
  text("progress", immediate ? "Selected presses" : "Completed");
  text("presses", num(total));
  text("pressDetail", batch ? num(s.qualifying) + " qualifying" : "Both levers");
  text("rewards", num(s.rewards));
  text("chartTitle", immediate ? "Press history" : "Presses per " + unit.toLowerCase());
  text("l1", num(left));
  text("l2", num(right));
  text("noData", s.state === "stopped" ? "No records to plot." :
    batch ? "Waiting for the first saved " + unit.toLowerCase() + "." : "Waiting for events.");
  draw();
  renderEvents();

  text("transport", batch ? "Buffered" : (s.mode ? "Event stream" : ""));
  const fields = [
    ["Start logged", s.started_at || "—"], ["Log span", clock(data.span)]
  ];
  if (s.current) fields.push([batch ? "Requested " + unit.toLowerCase() : "Current " + unit.toLowerCase(), num(s.current)]);
  if (batch && s.completed) {
    fields.push(["Rewarded " + unit.toLowerCase() + "s", (100 * s.rewards / s.completed).toFixed(1) + "%"]);
  }
  if (s.mode === "OMISSION") {
    fields.push(["Interval resets", num(s.resets)]);
    if (s.reward_limit) fields.push(["Reward progress", num(s.rewards) + " / " + num(s.reward_limit)]);
    if (s.duration_ms) fields.push(["Time limit", clock(Math.floor(s.duration_ms / 1000))]);
  }
  if (s.mode === "VI") fields.push(["Rewards earned", num(s.earned)], ["Cancelled", num(s.cancelled)]);
  if (s.aborted) fields.push(["Incomplete", num(s.aborted)]);
  if (s.dropped) fields.push(["Dropped timestamps", num(s.dropped)]);
  if (s.ended_at) fields.push(["Stop logged", s.ended_at]);
  fields.push(["Session folder", data.folder]);
  $("info").replaceChildren(...fields.map(([k, v]) => {
    const pair = document.createElement("div");
    pair.append(elem("dt", k), elem("dd", v));
    return pair;
  }));
  const notes = [
    batch ? "Counts update after MATLAB saves and acknowledges each " + unit.toLowerCase() + "." :
      "Counts update as MATLAB writes events to serial.log.",
    s.mode === "CRF" ? "A cycle can stay quiet until a selected press." : "",
    "Log activity alone cannot confirm the rig is running."
  ];
  text("note", notes.filter(Boolean).join(" "));
}

// A response belongs to one log session. Discard in-flight frames on rollover,
// disconnect, or when the viewer hides the page or closes the video panel.
let videoSession, videoTimer, videoRequest, frameUrl;

function clearFrame(message) {
  $("snapshot").hidden = true;
  $("snapshot").removeAttribute("src");
  if (frameUrl) URL.revokeObjectURL(frameUrl);
  frameUrl = null;
  text("frameStatus", "");
  $("videoMessage").hidden = false;
  text("videoMessage", message);
}

function syncVideo(session, restart = false) {
  $("preview").hidden = session === undefined;
  if (!restart && videoSession === session) return;
  videoSession = session;
  clearTimeout(videoTimer);
  videoRequest?.abort();
  videoRequest = null;
  clearFrame(session === null ? "Choose a timestamped GUI session folder to preview video." : "Waiting for a frame…");
  if (session && $("preview").open && !document.hidden) getFrame();
}

async function getFrame() {
  const request = new AbortController();
  videoRequest = request;
  const deadline = setTimeout(() => request.abort(), 5000);
  try {
    const response = await fetch("/api/frame.jpg", {
      cache: "no-store", signal: request.signal, headers: {"X-Session": videoSession}
    });
    if (!response.ok) throw new Error("Preview unavailable");
    if (response.headers.get("Content-Type") === "image/jpeg") {
      const blob = await response.blob();
      if (request !== videoRequest) return;
      const previous = frameUrl;
      frameUrl = URL.createObjectURL(blob);
      $("snapshot").src = frameUrl;
      $("snapshot").hidden = false;
      $("videoMessage").hidden = true;
      if (previous) URL.revokeObjectURL(previous);
      const seconds = Number(response.headers.get("X-Frame-Unchanged-Seconds"));
      text("frameStatus", seconds >= 2 ? "No newer frame for " + clock(seconds) :
        "Received " + new Date().toLocaleTimeString() + " · " + Math.ceil(blob.size / 1024) + " KiB");
    } else {
      const result = await response.json();
      if (request === videoRequest) clearFrame(result.message);
    }
  } catch {
    if (request === videoRequest) clearFrame("Video unavailable. Retrying…");
  } finally {
    clearTimeout(deadline);
    if (request === videoRequest) videoTimer = setTimeout(getFrame, Number($("videoRate").value));
  }
}

$("preview").ontoggle = $("videoRate").onchange = () => syncVideo(videoSession, true);

function renderEvents() {
  const events = data.session.recent;
  $("expand").hidden = events.length <= 6;
  $("expand").setAttribute("aria-expanded", String(expanded));
  text("expand", expanded ? "Show less" : "Show all");
  const items = events.slice(0, expanded ? events.length : 6).map(event => {
    const item = document.createElement("li");
    const stamp = event.time?.match(/\d\d:\d\d:\d\d/)?.[0] || "—";
    item.append(elem("time", stamp), elem("span", event.text));
    return item;
  });
  $("events").replaceChildren(...(items.length ? items : [elem("li", "No events yet.")]));
}

function rows() {
  return data.session.history.slice(-Number($("range").value));
}

function draw() {
  if (!data?.session) return;
  const series = rows();
  const svg = $("chart");
  $("noData").hidden = Boolean(series.length);
  $("inspect").hidden = !series.length;
  svg.style.display = series.length ? "block" : "none";
  if (!series.length) return;
  const unit = unitOf(data.session.mode);
  const index = series.findIndex(row => row.index === selected);
  const position = index < 0 ? series.length - 1 : index;
  const current = series[position];
  const w = svg.clientWidth, h = svg.clientHeight;
  if (w < 60 || h < 40) return; // Hidden tab or view being resized
  const baseline = h - 24;
  const top = 9, left = 32;
  const step = (w - left - 9) / series.length;
  const bar = Math.min(step * 0.69, 35);
  const max = Math.max(...series.map(row => row.l1 + row.l2), 1);
  const grid = Math.ceil(max / 4);
  const high = Math.ceil(max / grid) * grid;
  const scale = (baseline - top) / high;

  function shape(name, attrs, label) {
    const node = document.createElementNS(svg.namespaceURI, name);
    for (const [key, value] of Object.entries(attrs)) node.setAttribute(key, value);
    if (label != null) node.textContent = label;
    svg.append(node);
  }
  svg.replaceChildren();
  for (let count = 0; count <= high; count += grid) {
    const y = baseline - count * scale;
    shape("line", {x1:left - 3, x2:w, y1:y, y2:y, class:"grid"});
    shape("text", {x:left - 9, y:y + 4, "text-anchor":"end"}, count);
  }
  const stride = Math.ceil(series.length / (w > 420 ? 7 : 4));
  series.forEach((row, i) => {
    const x = left + step * (i + 0.5);
    if (position === i) shape("rect", {
      x: x - bar / 2 - 2, y: 1, width: bar + 4, height: baseline - 1, rx: 4, class: "highlight"
    });
    let y = baseline;
    for (const key of ["l2", "l1"]) {
      const height = row[key] * scale;
      y -= height;
      if (height) shape("rect", {x:x - bar/2, y, width:bar, height, rx:Math.min(3,bar/4), class:key});
    }
    if (i === series.length - 1 || (i % stride === 0 && (series.length - 1 - i) * step > 35))
      shape("text", {x, y:h - 4, "text-anchor":"middle"}, row.index);
  });
  const outcome = current.rewards ? "Reward" :
    current.index === data.session.current ? "Open" : "No reward";
  $("details").replaceChildren(elem("b", unit + " " + current.index),
    "  ·  L1 " + current.l1 + "  ·  L2 " + current.l2 + "  ·  " + outcome);
  $("back").disabled = position === 0;
  $("forward").disabled = position === series.length - 1;
}

function select(position) {
  const series = rows();
  selected = position >= 0 && position < series.length - 1 ? series[position].index : null;
  draw();
}

$("chart").onclick = event => {
  const rect = $("chart").getBoundingClientRect();
  select(Math.max(0, Math.floor((event.clientX - rect.left - 32) * rows().length / (rect.width - 41))));
};
$("back").onclick = () => {
  const index = rows().findIndex(row => row.index === selected);
  select((index < 0 ? rows().length - 1 : index) - 1);
};
$("forward").onclick = () => select(rows().findIndex(row => row.index === selected) + 1);
$("range").onchange = () => select(-1);
$("expand").onclick = () => { expanded = !expanded; renderEvents(); };
$("help").onclick = () => $("about").showModal();
new ResizeObserver(draw).observe($("plot"));

async function refresh() {
  if (fetching) return;
  clearTimeout(timer);
  fetching = true;
  const controller = new AbortController();
  const deadline = setTimeout(() => controller.abort(), 6000);
  try {
    const response = await fetch("/api/status", {cache:"no-store", signal:controller.signal});
    if (!response.ok) throw new Error("Server unavailable");
    render(await response.json());
    $("offline").hidden = true;
    text("connection", "Connected");
    $("connection").className = "online";
  } catch {
    syncVideo(undefined);
    $("offline").hidden = false;
    text("connection", "Offline");
    $("connection").className = "offline";
    if (data?.session) {
      text("last", "Last known entry");
      text("state", "Last known");
      $("state").className = "quiet";
    }
  } finally {
    clearTimeout(deadline);
    fetching = false;
    if (!document.hidden) timer = setTimeout(refresh, 2000);
  }
}
document.addEventListener("visibilitychange", () => {
  if (document.hidden) {
    clearTimeout(timer);
    syncVideo(undefined);
  }
  else refresh();
});
refresh();
