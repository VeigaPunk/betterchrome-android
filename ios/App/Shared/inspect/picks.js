// The recent picks of this browser session: what the panel lists, compares and exports.
// Pure and DOM-free. The background owns the stored list; it lives in `storage.session`, so
// nothing a user picked outlives the browser session.

export const MAX_PICKS = 24;

/** `#rrggbb`, or `#rrggbbaa` when the pixel is not opaque. */
export function hexOf([r, g, b, a = 255]) {
  const bytes = a === 255 ? [r, g, b] : [r, g, b, a];
  return `#${bytes.map((value) => value.toString(16).padStart(2, "0")).join("")}`;
}

/** What the list keeps of a result: a whole pixel pick, or the main run of a font pick. */
function summarize(result) {
  if (result?.kind === "pixel") return result;
  const run = result?.kind === "font" ? result.report.runs[0] : undefined;
  if (!run) return null;
  const { fontFamily = "", fontSize = "", fontWeight = "" } = run.computed ?? {};
  return {
    kind: "font",
    at: result.at,
    family: run.rendered?.family ?? fontFamily,
    size: fontSize,
    weight: fontWeight,
  };
}

/** The value a pick stands for: equal values are one entry in the list. */
export function pickText(pick) {
  return pick.kind === "pixel" ? hexOf(pick.rgba) : [pick.weight, pick.size, pick.family].filter(Boolean).join(" ");
}

/** The list with `result` in front; a repeated value moves to the front instead of repeating. */
export function addPick(picks, result) {
  const list = Array.isArray(picks) ? picks : [];
  const pick = summarize(result);
  if (!pick) return list;
  const text = pickText(pick);
  return [pick, ...list.filter((entry) => pickText(entry) !== text)].slice(0, MAX_PICKS);
}

function luminance(rgba) {
  const [r, g, b] = rgba.slice(0, 3).map((value) => {
    const channel = value / 255;
    return channel <= 0.04045 ? channel / 12.92 : ((channel + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

/**
 * WCAG 2 contrast of two opaque pixels. The ratio is truncated, never rounded up to a
 * threshold it does not reach.
 */
export function contrast(first, second) {
  const [darker, lighter] = [luminance(first), luminance(second)].sort((a, b) => a - b);
  const exact = (lighter + 0.05) / (darker + 0.05);
  let level = "fails AA";
  if (exact >= 7) level = "passes AAA";
  else if (exact >= 4.5) level = "passes AA";
  else if (exact >= 3) level = "passes AA for large text only";
  return { ratio: Math.floor(exact * 100 + 1e-9) / 100, level };
}

/**
 * The shade of `color` closest to it that passes AA against `other`: `color` mixed toward
 * black or toward white in 1/255 steps. One of the two always gets there.
 */
export function passingShade(color, other) {
  const start = color.slice(0, 3);
  for (let step = 0; step <= 255; step += 1) {
    const shades = [0, 255]
      .map((end) => start.map((value) => Math.round(value + ((end - value) * step) / 255)))
      .filter((shade) => contrast(shade, other).ratio >= 4.5);
    if (shades.length > 0) {
      const distance = (shade) => shade.reduce((sum, value, index) => sum + (value - start[index]) ** 2, 0);
      return [...shades.sort((a, b) => distance(a) - distance(b))[0], 255];
    }
  }
  return null;
}

/** The picked colors as CSS custom properties, newest first. */
export function paletteCss(picks) {
  const lines = picks.filter((pick) => pick.kind === "pixel")
    .map((pick, index) => `  --picked-${index + 1}: ${pickText(pick)};`);
  return lines.length > 0 ? `:root {\n${lines.join("\n")}\n}\n` : "";
}
