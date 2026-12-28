// The inspector panel: every notation of a picked color, every declaration of a picked font.
// The formatters are the repo's own lib/parsing modules and the extension's contrast math.
import { formatAll, fromRgba8 } from "./color/index.js";
import { formatFontAll } from "./font/index.js";
import { contrast, hexOf, passingShade } from "./picks.js";

const out = document.getElementById("out");
const MAX_PICKS = 12;

function el(tag, props = {}, ...children) {
  const node = Object.assign(document.createElement(tag), props);
  node.append(...children.filter((child) => child !== null && child !== undefined));
  return node;
}

function copy(text, row) {
  const box = el("textarea", { value: text });
  document.body.append(box);
  box.select();
  const copied = document.execCommand("copy");
  box.remove();
  if (!copied) return;
  row.classList.add("copied");
  setTimeout(() => row.classList.remove("copied"), 900);
}

function row(label, text) {
  const node = el("button", { className: "row", type: "button", ariaLabel: `Copy ${label}: ${text}` }, el("span", { textContent: label }), el("code", { textContent: text }));
  node.addEventListener("click", () => copy(text, node));
  return node;
}

function rows(list) {
  const nodes = [];
  let family = "";
  for (const item of list) {
    if (!item.text) continue;
    if (item.family !== family) nodes.push(el("h2", { textContent: item.family }));
    family = item.family;
    nodes.push(row(item.label, item.text));
  }
  return nodes;
}

function verdict(color, against, name) {
  const result = contrast(color, against);
  const passes = result.ratio >= 4.5;
  const nodes = [el("p", { className: passes ? "pass" : "fail", textContent: `${result.ratio}:1 against ${name}, ${result.level}` })];
  if (!passes) nodes.push(row("Nearest shade that passes AA", hexOf(passingShade(color, against))));
  return nodes;
}

function recent() {
  try {
    const list = JSON.parse(localStorage.getItem("picks") ?? "[]");
    return Array.isArray(list) ? list.filter((p) => Array.isArray(p) && p.length === 3) : [];
  } catch {
    return [];
  }
}

function showColor(rgb, against) {
  const hex = hexOf(rgb);
  const others = recent().filter((pick) => hexOf(pick) !== hex);
  localStorage.setItem("picks", JSON.stringify([rgb, ...others].slice(0, MAX_PICKS)));
  const partner = against ?? others[0];
  const swatch = el("div", { className: "swatch" });
  swatch.style.background = hex;
  const picks = el("div", { className: "picks" });
  for (const pick of others) {
    const button = el("button", { type: "button", ariaLabel: `Compare with ${hexOf(pick)}`, ariaPressed: String(pick === partner) });
    button.style.background = hexOf(pick);
    button.addEventListener("click", () => showColor(rgb, pick));
    picks.append(button);
  }
  out.replaceChildren(
    el("div", { className: "head" }, swatch, el("div", {}, el("h1", { textContent: hex }), el("p", { textContent: "Tap a row to copy it" }))),
    ...(partner ? [el("h2", { textContent: "Contrast with an earlier pick" }), picks, ...verdict(rgb, partner, hexOf(partner))] : []),
    ...rows(formatAll(fromRgba8(...rgb))),
  );
}

function showFont({ run, context, colors }) {
  const sample = el("div", { className: "sample", textContent: run.sample });
  sample.style.background = hexOf(colors.background);
  sample.style.color = hexOf(colors.text);
  const family = run.computed.fontFamily ?? "";
  out.replaceChildren(
    sample,
    el("h1", { textContent: family.split(",")[0].replace(/["']/g, "").trim() }),
    el("p", { textContent: `${run.computed.fontSize}, weight ${run.computed.fontWeight}, <${run.element.description}>` }),
    el("h2", { textContent: "Contrast" }),
    ...(colors.image ? [el("p", { textContent: "There is an image behind this text, so contrast can't be measured." })] : verdict(colors.text, colors.background, "its background")),
    ...rows(formatFontAll(run, context)),
  );
}

globalThis.show = (kind, value, dark) => {
  document.documentElement.classList.toggle("dark", dark);
  if (kind === "color") showColor(value);
  else showFont(value);
};
