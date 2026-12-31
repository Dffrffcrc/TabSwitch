(() => {
  const icons = [...document.querySelectorAll('link[rel~="icon" i], link[rel~="apple-touch-icon" i]')]
    .filter((link) => link.href && !/mask-icon/i.test(link.rel))
    .map((link) => ({ href: link.href, touch: /apple/i.test(link.rel), size: parseInt(link.sizes.value, 10) || 0 }))
    .sort((a, b) => a.touch - b.touch || (b.size >= 32) - (a.size >= 32) || a.size - b.size)
    .map((link) => link.href);
  if (/^https?:/.test(location.protocol)) icons.push(new URL("/favicon.ico", location.href).href);
  const width = innerWidth;
  const height = width / 1.6;
  const marks = [];
  let budget = 5000;
  let pictures = 14;
  const clear = /^(transparent|rgba\(.*, 0\))$/;

  function visit(element, clip) {
    if (budget-- < 0 || marks.length > 1800) return;
    const style = getComputedStyle(element);
    if (style.display === "none" || Number(style.opacity) < 0.1) return;
    const box = element.getBoundingClientRect();
    const shown = style.visibility === "visible";
    const inside = box.width > 0 && box.height > 0 && box.right > clip[0] && box.bottom > clip[1] && box.left < clip[2] && box.top < clip[3];
    let inner = clip;
    if (style.overflowX !== "visible" && element !== document.body && element !== document.documentElement) {
      if (!inside) return;
      inner = [Math.max(clip[0], box.left), Math.max(clip[1], box.top), Math.min(clip[2], box.right), Math.min(clip[3], box.bottom)];
    }
    if (inside && shown) {
      const place = { box: [box.left, box.top, box.width, box.height], clip, radius: parseFloat(style.borderTopLeftRadius) || 0 };
      if (!clear.test(style.backgroundColor)) marks.push({ ...place, fill: style.backgroundColor });
      if (element.localName === "img" || element.localName === "video" || element.localName === "canvas") {
        let source = null;
        if (box.width > 12 && pictures-- > 0 && (element.localName !== "img" || element.naturalWidth)) {
          try {
            const canvas = document.createElement("canvas");
            canvas.width = Math.max(1, Math.min(320, Math.round(box.width * 320 / width)));
            canvas.height = Math.max(1, Math.round(canvas.width * box.height / box.width));
            canvas.getContext("2d").drawImage(element, 0, 0, canvas.width, canvas.height);
            source = canvas.toDataURL("image/png");
          } catch {}
        }
        marks.push(source ? { ...place, source } : { ...place, fill: "rgba(128, 128, 128, 0.3)" });
      }
    }
    for (const child of element.shadowRoot ? element.shadowRoot.childNodes : element.childNodes) {
      if (child.nodeType === 1) visit(child, inner);
      if (child.nodeType !== 3 || !shown || !child.data.trim()) continue;
      const range = document.createRange();
      range.selectNodeContents(child);
      const lines = [...range.getClientRects()].filter((line) => line.width > 1);
      const total = lines.reduce((sum, line) => sum + line.width, 0);
      const text = child.data.replace(/\s+/g, " ").trim();
      let start = 0;
      for (const line of lines) {
        const end = start + text.length * line.width / total;
        if (line.right > inner[0] && line.left < inner[2] && line.bottom > inner[1] && line.top < inner[3]) {
          marks.push({ box: [line.left, line.top, line.width, line.height], clip: inner, text: text.slice(Math.round(start), Math.round(end)).trim(), color: style.color, font: `${style.fontWeight} ${style.fontSize} ${style.fontFamily}` });
        }
        start = end;
      }
    }
  }

  if (document.body && width > 0) visit(document.documentElement, [0, 0, width, height]);
  const base = [document.body, document.documentElement].filter(Boolean).map((element) => getComputedStyle(element).backgroundColor).find((color) => !clear.test(color));
  const dark = /dark/.test(getComputedStyle(document.documentElement).colorScheme) && matchMedia("(prefers-color-scheme: dark)").matches;
  return { icons, width, marks, base: base || (dark ? "#1e1e1e" : "#ffffff") };
})();
