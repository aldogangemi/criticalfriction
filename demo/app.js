// Critical Friction demo: a bring-your-own-key chat client with no server.
// The key and the conversation go only from this browser to the chosen provider.
"use strict";

(function () {
  const PROMPT = window.CF_PROMPT || "";
  const MAX_TOKENS = 4096;

  // Defaults checked against the providers' model pages in December 2026.
  // Use the "list" button to load the models your key can actually use.
  const PROVIDERS = {
    anthropic: {
      label: "Anthropic",
      defaultModel: "claude-sonnet-5-5",
      suggestions: ["claude-sonnet-5-5", "claude-opus-5-5", "claude-haiku-5-5"],
      keyHint: "Create a key at console.anthropic.com (starts with sk-ant-).",
    },
    openai: {
      label: "OpenAI",
      defaultModel: "gpt-6.2-sol",
      suggestions: ["gpt-6.2-sol", "gpt-6.2-astra", "gpt-6.1-terra"],
      keyHint: "Create a key at platform.openai.com (starts with sk-). A ChatGPT subscription does not include API access.",
    },
    gemini: {
      label: "Google Gemini",
      defaultModel: "gemini-3.8-flash",
      suggestions: ["gemini-3.8-flash", "gemini-4-argon", "gemini-3.5-flash-lite"],
      keyHint: "Create a key at aistudio.google.com (Get API key). A free tier is available; check its data-use terms.",
    },
    openrouter: {
      label: "OpenRouter",
      defaultModel: "anthropic/claude-sonnet-5-5",
      suggestions: [],
      keyHint: "One key at openrouter.ai gives access to models from many providers.",
    },
    custom: {
      label: "OpenAI-compatible",
      defaultModel: "",
      suggestions: [],
      keyHint: "Leave empty if your server needs no key.",
    },
  };

  const $ = (id) => document.getElementById(id);
  const els = {
    provider: $("provider"), baseUrl: $("baseUrl"), baseUrlRow: $("baseUrlRow"),
    apiKey: $("apiKey"), showKey: $("showKey"), rememberKey: $("rememberKey"), keyHint: $("keyHint"),
    model: $("model"), modelList: $("modelList"), loadModels: $("loadModels"), modelHint: $("modelHint"),
    profile: $("profile"), log: $("log"), input: $("input"), send: $("send"), composer: $("composer"),
    status: $("status"), newChat: $("newChat"), exportMd: $("exportMd"), exportJson: $("exportJson"),
    copyPrompt: $("copyPrompt"), promptView: $("promptView"), forgetKey: $("forgetKey"),
    toggleSettings: $("toggleSettings"), settings: $("settings"),
    stProfile: $("stProfile"), stDepth: $("stDepth"), stCal: $("stCal"), stOv: $("stOv"),
  };

  // messages: [{role: "user"|"assistant", content, at, profile?, userModel?}]
  let messages = [];
  let busy = false;
  let sessionStart = new Date().toISOString();

  // ---------- settings persistence ----------
  const PREF_KEY = "cf-demo-prefs";
  const keyStoreName = (p) => "cf-demo-key-" + p;

  function loadPrefs() {
    try { return JSON.parse(localStorage.getItem(PREF_KEY)) || {}; } catch (_) { return {}; }
  }
  function savePrefs() {
    const prefs = loadPrefs();
    prefs.provider = els.provider.value;
    prefs.models = prefs.models || {};
    prefs.models[els.provider.value] = els.model.value.trim();
    prefs.baseUrl = els.baseUrl.value.trim();
    prefs.profile = els.profile.value;
    localStorage.setItem(PREF_KEY, JSON.stringify(prefs));
  }
  function readKey(p) {
    return sessionStorage.getItem(keyStoreName(p)) || localStorage.getItem(keyStoreName(p)) || "";
  }
  function storeKey() {
    const p = els.provider.value;
    const k = els.apiKey.value.trim();
    sessionStorage.removeItem(keyStoreName(p));
    localStorage.removeItem(keyStoreName(p));
    if (!k) return;
    (els.rememberKey.checked ? localStorage : sessionStorage).setItem(keyStoreName(p), k);
  }

  function applyProvider() {
    const p = els.provider.value;
    const cfg = PROVIDERS[p];
    const prefs = loadPrefs();
    els.baseUrlRow.hidden = p !== "custom";
    els.apiKey.value = readKey(p);
    els.rememberKey.checked = !!localStorage.getItem(keyStoreName(p));
    els.keyHint.textContent = cfg.keyHint;
    els.model.value = (prefs.models && prefs.models[p]) || cfg.defaultModel;
    setModelOptions(cfg.suggestions);
    els.modelHint.textContent = "";
  }

  function setModelOptions(list) {
    els.modelList.replaceChildren(...list.map((m) => {
      const o = document.createElement("option");
      o.value = m;
      return o;
    }));
  }

  // ---------- provider calls ----------
  function baseUrl() {
    return els.baseUrl.value.trim().replace(/\/+$/, "");
  }

  async function readError(res) {
    let text = "";
    try { text = await res.text(); } catch (_) { /* ignore */ }
    let msg = text;
    try {
      const j = JSON.parse(text);
      msg = (j.error && (j.error.message || j.error)) || j.message || text;
    } catch (_) { /* not JSON */ }
    if (typeof msg !== "string") msg = JSON.stringify(msg);
    return `HTTP ${res.status}: ${msg.slice(0, 500)}`;
  }

  async function callModel(history, signal) {
    const p = els.provider.value;
    const key = els.apiKey.value.trim();
    const model = els.model.value.trim();
    if (!model) throw new Error("Choose a model first.");
    if (!key && p !== "custom") throw new Error("Paste your API key in Settings first.");
    const chat = history.map((m) => ({ role: m.role, content: m.content }));

    if (p === "anthropic") {
      const res = await fetch("https://api.anthropic.com/v1/messages", {
        method: "POST", signal,
        headers: {
          "content-type": "application/json",
          "x-api-key": key,
          "anthropic-version": "2023-06-01",
          "anthropic-dangerous-direct-browser-access": "true",
        },
        body: JSON.stringify({ model, max_tokens: MAX_TOKENS, system: PROMPT, messages: chat }),
      });
      if (!res.ok) throw new Error(await readError(res));
      const j = await res.json();
      return (j.content || []).filter((b) => b.type === "text").map((b) => b.text).join("\n");
    }

    if (p === "gemini") {
      const url = "https://generativelanguage.googleapis.com/v1beta/models/" +
        encodeURIComponent(model.replace(/^models\//, "")) + ":generateContent";
      const res = await fetch(url, {
        method: "POST", signal,
        headers: { "content-type": "application/json", "x-goog-api-key": key },
        body: JSON.stringify({
          systemInstruction: { parts: [{ text: PROMPT }] },
          contents: chat.map((m) => ({ role: m.role === "assistant" ? "model" : "user", parts: [{ text: m.content }] })),
          generationConfig: { maxOutputTokens: MAX_TOKENS },
        }),
      });
      if (!res.ok) throw new Error(await readError(res));
      const j = await res.json();
      const cand = (j.candidates || [])[0];
      if (!cand) {
        const why = j.promptFeedback && j.promptFeedback.blockReason;
        throw new Error("No answer from Gemini" + (why ? ` (blocked: ${why})` : "") + ".");
      }
      return ((cand.content && cand.content.parts) || []).filter((x) => x.text && !x.thought).map((x) => x.text).join("");
    }

    // OpenAI, OpenRouter and OpenAI-compatible servers: Chat Completions.
    const endpoint = p === "openai" ? "https://api.openai.com/v1"
      : p === "openrouter" ? "https://openrouter.ai/api/v1" : baseUrl();
    if (!endpoint) throw new Error("Set the base URL of your endpoint.");
    const headers = { "content-type": "application/json" };
    if (key) headers.authorization = "Bearer " + key;
    if (p === "openrouter") headers["X-Title"] = "Critical Friction demo";
    const body = { model, messages: [{ role: "system", content: PROMPT }, ...chat] };
    if (p === "openai") body.max_completion_tokens = MAX_TOKENS; else body.max_tokens = MAX_TOKENS;
    const res = await fetch(endpoint + "/chat/completions", {
      method: "POST", signal, headers, body: JSON.stringify(body),
    });
    if (!res.ok) throw new Error(await readError(res));
    const j = await res.json();
    const c = j.choices && j.choices[0];
    const content = c && c.message && c.message.content;
    if (Array.isArray(content)) return content.map((x) => x.text || "").join("");
    return content || "";
  }

  async function listModels() {
    const p = els.provider.value;
    const key = els.apiKey.value.trim();
    let url, headers = {}, pick;
    if (p === "anthropic") {
      url = "https://api.anthropic.com/v1/models?limit=100";
      headers = { "x-api-key": key, "anthropic-version": "2023-06-01", "anthropic-dangerous-direct-browser-access": "true" };
      pick = (j) => (j.data || []).map((m) => m.id);
    } else if (p === "gemini") {
      url = "https://generativelanguage.googleapis.com/v1beta/models?pageSize=200";
      headers = { "x-goog-api-key": key };
      pick = (j) => (j.models || [])
        .filter((m) => (m.supportedGenerationMethods || []).includes("generateContent"))
        .map((m) => m.name.replace(/^models\//, ""));
    } else {
      const endpoint = p === "openai" ? "https://api.openai.com/v1"
        : p === "openrouter" ? "https://openrouter.ai/api/v1" : baseUrl();
      url = endpoint + "/models";
      if (key) headers = { authorization: "Bearer " + key };
      pick = (j) => (j.data || []).map((m) => m.id);
    }
    const res = await fetch(url, { headers });
    if (!res.ok) throw new Error(await readError(res));
    return pick(await res.json()).sort();
  }

  // ---------- parsing the protocol header ----------
  function parseHeader(text) {
    const out = {};
    const prof = text.match(/\[friction profile:\s*([^\]]+)\]/i);
    if (prof) out.profile = prof[1].trim();
    const um = text.match(/\[user model:\s*depth\s*=\s*([^,\]]+),\s*calibration\s*=\s*([^,\]]+),\s*overrides\s*=\s*([^\]\s,]+)/i);
    if (um) out.userModel = { depth: um[1].trim(), calibration: um[2].trim(), overrides: um[3].trim() };
    return out;
  }

  function updateState() {
    let profile = null, um = null;
    for (const m of messages) {
      if (m.role !== "assistant") continue;
      if (m.profile) profile = m.profile;
      if (m.userModel) um = m.userModel;
    }
    els.stProfile.textContent = profile || "–";
    els.stDepth.textContent = um ? um.depth : "?";
    els.stCal.textContent = um ? um.calibration : "?";
    els.stOv.textContent = um ? um.overrides : "–";
  }

  // ---------- safe rendering ----------
  function esc(s) {
    return s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  }

  function inline(s) {
    // s is already escaped
    s = s.replace(/`([^`\n]+)`/g, (_, c) => "<code>" + c + "</code>");
    s = s.replace(/\*\*([^*\n]+)\*\*/g, "<strong>$1</strong>");
    s = s.replace(/(^|[\s(])\*([^*\n]+)\*(?=[\s).,;:!?]|$)/g, "$1<em>$2</em>");
    s = s.replace(/\[(pedagogical|inferential|mixed)([^\]\n]*)\]/gi, (_, t, rest) => {
      const cls = { pedagogical: "ped", inferential: "inf", mixed: "mix" }[t.toLowerCase()];
      return `<span class="tag ${cls}">${t}${rest}</span>`;
    });
    s = s.replace(/\[(friction profile|user model):([^\]\n]*)\]/gi, (_, t, rest) => `<span class="hdr">${t}:${rest}</span>`);
    return s;
  }

  function render(md) {
    const parts = md.split(/```[^\n]*\n?/);
    let html = "";
    parts.forEach((chunk, i) => {
      if (i % 2 === 1) { html += "<pre><code>" + esc(chunk) + "</code></pre>"; return; }
      const lines = esc(chunk).split("\n");
      let list = null;
      for (const line of lines) {
        const li = line.match(/^\s*(?:[-*•]|\d+[.)])\s+(.*)$/);
        const ordered = /^\s*\d+[.)]\s/.test(line);
        if (li) {
          const tag = ordered ? "ol" : "ul";
          if (list !== tag) { if (list) html += `</${list}>`; html += `<${tag}>`; list = tag; }
          html += "<li>" + inline(li[1]) + "</li>";
          continue;
        }
        if (list) { html += `</${list}>`; list = null; }
        const h = line.match(/^(#{1,4})\s+(.*)$/);
        if (h) { html += `<h${h[1].length + 2}>` + inline(h[2]) + `</h${h[1].length + 2}>`; continue; }
        const q = line.match(/^&gt;\s?(.*)$/);
        if (q) { html += "<blockquote>" + inline(q[1]) + "</blockquote>"; continue; }
        if (line.trim() === "") { html += '<div class="gap"></div>'; continue; }
        html += "<p>" + inline(line) + "</p>";
      }
      if (list) html += `</${list}>`;
    });
    return html;
  }

  function addBubble(role, text, extraClass) {
    const intro = els.log.querySelector(".intro");
    if (intro) intro.remove();
    const div = document.createElement("div");
    div.className = "msg " + role + (extraClass ? " " + extraClass : "");
    if (role === "assistant") div.innerHTML = render(text);
    else div.textContent = text;
    els.log.appendChild(div);
    els.log.scrollTop = els.log.scrollHeight;
    return div;
  }

  // ---------- conversation ----------
  async function send(text) {
    if (busy) return;
    text = text.trim();
    if (!text) return;
    if (messages.length === 0 && els.profile.value && !/^\/profile\b/.test(text)) {
      text = `/profile ${els.profile.value}\n\n${text}`;
    }
    messages.push({ role: "user", content: text, at: new Date().toISOString() });
    addBubble("user", text);
    els.input.value = "";
    busy = true;
    els.send.disabled = true;
    const pending = addBubble("assistant", "…", "pending");
    els.status.textContent = `Waiting for ${PROVIDERS[els.provider.value].label} · ${els.model.value.trim()}`;
    const t0 = performance.now();
    try {
      const reply = await callModel(messages);
      if (!reply.trim()) throw new Error("The model returned an empty answer.");
      const meta = parseHeader(reply);
      messages.push({ role: "assistant", content: reply, at: new Date().toISOString(),
        provider: els.provider.value, model: els.model.value.trim(), ...meta });
      pending.classList.remove("pending");
      pending.innerHTML = render(reply);
      if (!meta.profile) {
        const warn = document.createElement("p");
        warn.className = "warn small";
        warn.textContent = "This answer has no friction-profile header: the model did not follow the protocol format.";
        pending.appendChild(warn);
      }
      els.status.textContent = `Answered in ${((performance.now() - t0) / 1000).toFixed(1)} s`;
      updateState();
    } catch (err) {
      messages.pop(); // let the user retry the same message
      els.input.value = text;
      pending.classList.remove("pending");
      pending.classList.add("error");
      pending.textContent = explainError(err);
      els.status.textContent = "";
    } finally {
      busy = false;
      els.send.disabled = false;
      els.log.scrollTop = els.log.scrollHeight;
    }
  }

  function explainError(err) {
    const msg = String(err && err.message || err);
    if (err instanceof TypeError || /Failed to fetch|NetworkError|Load failed/i.test(msg)) {
      return "Could not reach the provider. Check your connection; for a custom endpoint, check the URL and that it allows CORS requests from this page. (" + msg + ")";
    }
    if (/HTTP 401|HTTP 403|invalid.*key|API key/i.test(msg)) return "The provider refused the key. " + msg;
    if (/HTTP 404/.test(msg)) return "Model or endpoint not found: use the \"list\" button to see the models your key can use. " + msg;
    if (/HTTP 429/.test(msg)) return "Rate limit or quota reached on your account. " + msg;
    return msg;
  }

  function newConversation() {
    if (busy) return;
    messages = [];
    sessionStart = new Date().toISOString();
    els.log.replaceChildren();
    const p = document.createElement("p");
    p.className = "muted small";
    p.textContent = "New conversation. The previous one is gone unless you exported it.";
    els.log.appendChild(p);
    updateState();
    els.status.textContent = "";
    els.input.focus();
  }

  // ---------- export ----------
  function download(name, type, text) {
    const a = document.createElement("a");
    a.href = URL.createObjectURL(new Blob([text], { type }));
    a.download = name;
    document.body.appendChild(a);
    a.click();
    setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 1000);
  }
  function stamp() { return sessionStart.replace(/[:]/g, "-").replace(/\..*$/, ""); }

  async function promptDigest() {
    try {
      const buf = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(PROMPT));
      return Array.from(new Uint8Array(buf)).slice(0, 8).map((b) => b.toString(16).padStart(2, "0")).join("");
    } catch (_) { return "unavailable"; }
  }

  async function exportJson() {
    const data = {
      tool: "critical-friction demo",
      article: "doi:10.1016/j.cogsys.2026.101511",
      session_start: sessionStart,
      exported_at: new Date().toISOString(),
      provider: els.provider.value,
      model: els.model.value.trim(),
      fixed_profile: els.profile.value || null,
      system_prompt_sha256_16: await promptDigest(),
      messages,
    };
    download(`critical-friction-${stamp()}.json`, "application/json", JSON.stringify(data, null, 2));
  }

  function exportMd() {
    const lines = [`# Critical Friction session, ${sessionStart}`, "",
      `Provider: ${els.provider.value}; model: ${els.model.value.trim()}`, ""];
    for (const m of messages) {
      lines.push(`## ${m.role === "user" ? "User" : "Assistant"} (${m.at})`, "", m.content, "");
    }
    download(`critical-friction-${stamp()}.md`, "text/markdown", lines.join("\n"));
  }

  // ---------- wiring ----------
  const prefs = loadPrefs();
  if (prefs.provider && PROVIDERS[prefs.provider]) els.provider.value = prefs.provider;
  if (prefs.baseUrl) els.baseUrl.value = prefs.baseUrl;
  if (prefs.profile !== undefined) els.profile.value = prefs.profile;
  applyProvider();
  els.promptView.textContent = PROMPT || "prompt.js did not load.";
  if (!PROMPT) els.status.textContent = "The system prompt did not load: run scripts/build_demo_prompt.py.";

  els.provider.addEventListener("change", () => { applyProvider(); savePrefs(); });
  els.model.addEventListener("change", savePrefs);
  els.baseUrl.addEventListener("change", savePrefs);
  els.profile.addEventListener("change", savePrefs);
  els.apiKey.addEventListener("change", storeKey);
  els.rememberKey.addEventListener("change", storeKey);
  els.showKey.addEventListener("click", () => {
    const show = els.apiKey.type === "password";
    els.apiKey.type = show ? "text" : "password";
    els.showKey.textContent = show ? "hide" : "show";
  });
  els.forgetKey.addEventListener("click", () => {
    Object.keys(PROVIDERS).forEach((p) => { localStorage.removeItem(keyStoreName(p)); sessionStorage.removeItem(keyStoreName(p)); });
    els.apiKey.value = "";
    els.rememberKey.checked = false;
    els.status.textContent = "Stored keys removed from this browser.";
  });
  els.loadModels.addEventListener("click", async () => {
    els.modelHint.textContent = "Loading…";
    els.loadModels.disabled = true;
    try {
      const list = await listModels();
      setModelOptions(list);
      els.modelHint.textContent = `${list.length} models available to this key. Click the field to pick one.`;
    } catch (err) {
      els.modelHint.textContent = explainError(err);
    } finally {
      els.loadModels.disabled = false;
    }
  });
  els.composer.addEventListener("submit", (e) => { e.preventDefault(); send(els.input.value); });
  els.input.addEventListener("keydown", (e) => {
    if (e.key === "Enter" && !e.shiftKey && !e.isComposing) { e.preventDefault(); send(els.input.value); }
  });
  document.querySelectorAll(".cmd").forEach((b) => b.addEventListener("click", () => {
    const extra = els.input.value.trim();
    send(b.dataset.cmd + (extra ? " " + extra : ""));
  }));
  els.newChat.addEventListener("click", newConversation);
  els.exportJson.addEventListener("click", exportJson);
  els.exportMd.addEventListener("click", exportMd);
  els.copyPrompt.addEventListener("click", async () => {
    try { await navigator.clipboard.writeText(PROMPT); els.status.textContent = "System prompt copied."; }
    catch (_) { els.status.textContent = "Copy failed: select the text below and copy it by hand."; }
  });
  els.toggleSettings.addEventListener("click", () => {
    const hidden = els.settings.classList.toggle("collapsed");
    els.toggleSettings.setAttribute("aria-expanded", String(!hidden));
  });

  // Test hook for automated checks; exposes no key.
  window.__cfDemo = { parseHeader, render, get messages() { return messages; } };
})();
