// The font of the text at a point, given as fractions of the visible page. Returns JSON text in
// the FontRun shape of lib/parsing/font, plus the colors behind it; null when there is no text.
// Runs in the page, on engines as old as Chromium 74: no optional chaining or nullish operators.
((fx, fy) => {
  const view = window.visualViewport;
  let x = view.offsetLeft + fx * view.width;
  let y = view.offsetTop + fy * view.height;
  let root = document;
  let el = root.elementFromPoint(x, y);
  while (el && el.shadowRoot) {
    const inner = el.shadowRoot.elementFromPoint(x, y);
    if (!inner || inner === el) break;
    el = inner;
  }
  const own = (node) => [...node.childNodes].filter((n) => n.nodeType === 3).map((n) => n.data).join(" ").replace(/\s+/g, " ").trim();
  while (el && !own(el)) el = el.children.length === 1 ? el.children[0] : null;
  if (!el) return null;
  const style = getComputedStyle(el);
  const computed = {};
  for (const key of ["fontFamily", "fontSize", "fontWeight", "fontStyle", "fontStretch", "fontVariantCaps", "fontVariantLigatures",
    "fontVariantNumeric", "fontVariantEastAsian", "fontVariantAlternates", "fontVariantPosition", "fontKerning", "fontOpticalSizing",
    "fontSizeAdjust", "fontSynthesis", "fontFeatureSettings", "fontVariationSettings", "lineHeight", "letterSpacing", "wordSpacing",
    "textTransform", "color"]) if (style[key]) computed[key] = style[key];

  // Any CSS color as sRGB bytes, read back from a canvas.
  const pen = document.createElement("canvas").getContext("2d", { willReadFrequently: true });
  const bytes = (color) => { pen.clearRect(0, 0, 1, 1); pen.fillStyle = "#000"; pen.fillStyle = color; pen.fillRect(0, 0, 1, 1); return [...pen.getImageData(0, 0, 1, 1).data]; };
  let behind = [255, 255, 255];
  const layers = [];
  let image = false;
  for (let node = el; node; node = node.parentElement || node.getRootNode().host) {
    const s = getComputedStyle(node);
    if (s.backgroundImage !== "none") image = true;
    const c = bytes(s.backgroundColor);
    if (c[3] > 0) layers.push(c);
    if (c[3] === 255) break;
  }
  const over = (top, under) => under.map((v, i) => Math.round(top[i] * top[3] / 255 + v * (1 - top[3] / 255)));
  for (const layer of layers.reverse()) behind = over(layer, behind);

  const first = (computed.fontFamily || "").split(",").map((f) => f.trim().replace(/^["']|["']$/g, ""));
  const loaded = [...document.fonts].filter((f) => f.status === "loaded" && first.includes(f.family.replace(/^["']|["']$/g, "")));
  const text = own(el);
  return JSON.stringify({
    run: {
      chars: text.length,
      sample: text.slice(0, 120),
      element: { description: el.localName },
      parentFontSizePx: el.parentElement ? parseFloat(getComputedStyle(el.parentElement).fontSize) : undefined,
      computed,
      rendered: loaded.length ? { family: loaded[0].family.replace(/^["']|["']$/g, ""), method: "face" } : undefined,
      faces: loaded.slice(0, 8).map((f) => ({ family: f.family.replace(/^["']|["']$/g, ""), style: f.style, weight: f.weight, stretch: f.stretch, unicodeRange: f.unicodeRange, display: f.display, status: f.status })),
    },
    context: { rootFontSizePx: parseFloat(getComputedStyle(document.documentElement).fontSize), viewport: { width: innerWidth, height: innerHeight } },
    colors: { text: over(bytes(style.color), behind), background: behind, image },
  });
})
