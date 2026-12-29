// Finds the article on the current page and returns it as JSON text: blocks of plain text runs,
// never markup. Evaluates to a string, or null when nothing on the page reads like an article.
// Runs in the page, on engines as old as Chromium 74: no optional chaining or nullish operators.
(() => {
  const SKIP = "script,style,noscript,template,nav,aside,footer,form,button,select,textarea,input,iframe,object,embed,svg,canvas,video,audio,dialog,[hidden],[aria-hidden=true],[role=navigation],[role=complementary],[role=banner],[role=dialog]";
  const NOISE = /(^|[\s_-])(ads?|advert\w*|banner|breadcrumbs?|comments?|cookie|consent|footer|menu|modal|newsletter|popup|promo|recirc|related|share|sharing|sidebar|social|sponsor\w*|subscribe|toolbar|toc|navbox|reflist|editsection|mw-jump-link)([\s_-]|$)/i;
  const noisy = (el) => el.matches(SKIP) || (NOISE.test(`${typeof el.className === "string" ? el.className : ""} ${el.id}`) && !el.matches("article,main,body"));
  const words = (el) => (el.textContent || "").trim().length;
  const linked = (el) => { let n = 0; for (const a of el.querySelectorAll("a")) n += words(a); return n; };

  // Every paragraph votes for its parent, and half as much for its grandparent.
  const score = new Map();
  for (const p of document.querySelectorAll("p,pre,blockquote")) {
    const size = words(p);
    if (size < 40 || p.closest(SKIP)) continue;
    const vote = 1 + Math.min(4, size / 120) + (p.textContent.match(/[,，、]/g) || []).length * 0.4;
    for (let el = p.parentElement, weight = 1; el && el !== document.documentElement && weight > 0.2; el = el.parentElement, weight /= 2) {
      score.set(el, (score.get(el) || 0) + vote * weight);
    }
  }
  let best = null, top = 0;
  for (const [el, raw] of score) {
    let value = raw * (1 - Math.min(0.95, linked(el) / (words(el) || 1)));
    if (el.matches("article,main,[role=main],[itemprop=articleBody]")) value *= 1.35;
    if (noisy(el)) value *= 0.2;
    if (value > top) { top = value; best = el; }
  }
  if (!best || words(best) < 280) return null;

  const blocks = [];
  const runsOf = (root) => {
    const runs = [];
    const walk = (node, style) => {
      if (node.nodeType === 3) {
        const s = node.data.replace(/\s+/g, " ");
        if (s) runs.push({ s, ...style });
        return;
      }
      if (node.nodeType !== 1 || noisy(node)) return;
      if (node.localName === "br") { runs.push({ s: " " }); return; }
      const next = { ...style };
      const tag = node.localName;
      if (tag === "b" || tag === "strong") next.b = 1;
      if (tag === "i" || tag === "em") next.i = 1;
      if (tag === "code" || tag === "kbd") next.c = 1;
      if (tag === "a" && /^https?:/.test(node.href)) next.a = node.href;
      for (const child of node.childNodes) walk(child, next);
    };
    for (const child of root.childNodes) walk(child, {});
    return runs;
  };
  const push = (t, el) => {
    const r = runsOf(el);
    if (r.some((run) => run.s.trim())) blocks.push({ t, r });
  };
  const image = (img) => {
    const src = img.currentSrc || img.src || img.dataset.src || "";
    if (/^https:/.test(src) && (img.naturalWidth || 300) >= 160) blocks.push({ t: "img", src, alt: img.alt || "" });
  };
  const visit = (el) => {
    if (blocks.length > 1500 || noisy(el)) return;
    const tag = el.localName;
    if (tag === "h1" || tag === "h2") return push("h2", el);
    if (/^h[3-6]$/.test(tag)) return push("h3", el);
    if (tag === "img") return image(el);
    if (tag === "pre") { blocks.push({ t: "pre", s: el.innerText }); return; }
    if (tag === "li" || tag === "blockquote" || tag === "p" || tag === "dd" || tag === "dt" || tag === "figcaption") {
      for (const img of el.querySelectorAll("img")) image(img);
      return push(tag === "li" || tag === "blockquote" ? tag : "p", el);
    }
    if (tag === "table") return;
    const block = [...el.children].some((c) => !/^(a|abbr|b|br|code|em|i|kbd|mark|q|s|small|span|strong|sub|sup|time|u)$/.test(c.localName));
    if (!block) return push("p", el);
    for (const child of el.children) visit(child);
  };
  for (const child of best.children) visit(child);

  const meta = (name) => {
    const el = document.querySelector(`meta[property="${name}"],meta[name="${name}"]`);
    return el && el.content ? el.content.trim() : "";
  };
  const h1 = document.querySelector("h1");
  const heading = h1 ? h1.textContent.replace(/\s+/g, " ").trim() : "";
  const title = heading || meta("og:title") || document.title;
  if (blocks[0] && blocks[0].t === "h2" && blocks[0].r.map((r) => r.s).join("").trim() === title) blocks.shift();
  return JSON.stringify({ title, byline: [meta("author"), location.hostname.replace(/^www\./, "")].filter(Boolean).join(", "), blocks });
})()
