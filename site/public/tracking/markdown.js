// markdown.js — Minimal, escape-first Markdown renderer for issue/PR bodies.
//
// Classic browser script with NO DOM access. It only defines
//   globalThis.TrackingMarkdown = { renderMarkdown }
// so it loads as a plain <script> in index.html and through `await import(...)`
// from Node tests (the package is "type": "module").
//
// Security model: bodies come from GitHub and the page keeps a GitHub token in
// localStorage, so no raw HTML from the body is ever emitted. Every text run is
// HTML-escaped BEFORE any Markdown markup is turned into tags, links only accept
// http(s) URLs, and the only tags produced are the fixed ones written below.
// Raw HTML in the body is therefore shown as text, except HTML comments (dropped,
// as GitHub does) and <br> (turned into a line break).
//
// Supported subset (GitHub-flavoured): ATX headings, paragraphs, hard breaks,
// fenced and indented code, blockquotes, bullet/ordered/task lists (nested by
// indentation), tables, horizontal rules, **bold**, *italic*, ~~strike~~,
// `code`, [links](https://...), <https://autolinks>, bare https URLs and #123
// issue references.

(function () {
  'use strict';

  function escapeHtml(s) {
    return String(s)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#039;');
  }

  // Attribute-safe URL: only absolute http(s) URLs, already escaped by the caller.
  function isSafeUrl(url) {
    return /^https?:\/\/[^\s]+$/i.test(url);
  }

  // Restore the entity-escaped characters of a URL so that it can be re-escaped
  // once as an attribute value (the text was escaped before link detection).
  function unescapeHtml(s) {
    return s
      .replace(/&quot;/g, '"')
      .replace(/&#039;/g, "'")
      .replace(/&lt;/g, '<')
      .replace(/&gt;/g, '>')
      .replace(/&amp;/g, '&');
  }

  function link(hrefEscaped, labelHtml) {
    const raw = unescapeHtml(hrefEscaped);
    if (!isSafeUrl(raw)) return labelHtml;
    return `<a href="${escapeHtml(raw)}" target="_blank" rel="noopener noreferrer">${labelHtml}</a>`;
  }

  // Inline formatting of one raw text run (escaped here). `issueUrl(n)` builds
  // the link of a `#n` reference (null → plain text).
  function renderInline(text, opts) {
    // 1. Pull code spans out first: their content is literal.
    const slots = [];
    const hold = html => `\u0000${slots.push(html) - 1}\u0000`;
    let s = text.replace(/(`+)([^`]|[^`][\s\S]*?[^`])\1(?!`)/g, (_, _t, code) =>
      hold(`<code>${escapeHtml(code.trim() === '' ? code : code.replace(/^ (.*) $/, '$1'))}</code>`));

    // 2. Escape everything else; from here on `s` is safe HTML text.
    s = escapeHtml(s);

    // 3. <br> written as raw HTML (escaped by step 2).
    s = s.replace(/&lt;br\s*\/?&gt;/gi, () => hold('<br>'));

    // 4. Autolinks <https://...> then [label](url "title").
    s = s.replace(/&lt;(https?:\/\/[^\s&]*(?:&amp;[^\s&]*)*?)&gt;/gi, (m, url) => hold(link(url, url)));
    s = s.replace(/!?\[([^\]]*)\]\(\s*([^\s()]*(?:\([^\s()]*\)[^\s()]*)*)(?:\s+&quot;[^)]*&quot;)?\s*\)/g, (m, label, url) =>
      hold(link(url, label || url)));

    // 5. Bare URLs (not inside an already built tag, protected by the slots).
    s = s.replace(/\bhttps?:\/\/[^\s<\u0000]*[^\s<\u0000.,;:!?)\]'"*_~]/gi, url => {
      // Do not swallow a trailing escaped entity such as &quot;
      const m = url.match(/^(.*?)(&(?:quot|#039|gt|lt);.*)$/);
      if (m) return hold(link(m[1], m[1])) + m[2];
      return hold(link(url, url));
    });

    // 6. Emphasis.
    s = s.replace(/\*\*(?=\S)([\s\S]*?\S)\*\*/g, '<strong>$1</strong>');
    s = s.replace(/(^|[^\w])__(?=\S)([\s\S]*?\S)__(?!\w)/g, '$1<strong>$2</strong>');
    s = s.replace(/~~(?=\S)([\s\S]*?\S)~~/g, '<del>$1</del>');
    s = s.replace(/(^|[^*\w])\*(?=[^\s*])([^*]*?[^\s*])\*(?!\*)/g, '$1<em>$2</em>');
    s = s.replace(/(^|[^\w])_(?=[^\s_])([^_]*?[^\s_])_(?!\w)/g, '$1<em>$2</em>');

    // 7. Issue references #123 (not part of a word or of an entity like &#039;).
    if (opts && typeof opts.issueUrl === 'function') {
      s = s.replace(/(^|[^\w&])#(\d+)\b/g, (m, pre, n) => {
        const url = opts.issueUrl(Number(n));
        return url ? pre + hold(link(escapeHtml(url), `#${n}`)) : m;
      });
    }

    // 8. Character references written in the body (&amp; &copy; &#233;) were
    // double-escaped by step 2: restore them. They only ever decode to text.
    s = s.replace(/&amp;(#\d{1,7}|#x[0-9a-f]{1,6}|[a-z][a-z0-9]{1,31});/gi, '&$1;');

    // 9. Put the held fragments back (they may nest: resolve until stable).
    let prev;
    do {
      prev = s;
      s = s.replace(/\u0000(\d+)\u0000/g, (_, i) => slots[Number(i)]);
    } while (s !== prev);
    return s;
  }

  const RE_FENCE = /^ {0,3}(`{3,}|~{3,})\s*([\w+-]*)[^`]*$/;
  const RE_HEADING = /^ {0,3}(#{1,6})(?:\s+(.*?))?(?:\s+#+)?\s*$/;
  const RE_HR = /^ {0,3}([-*_])(?:\s*\1){2,}\s*$/;
  const RE_QUOTE = /^ {0,3}> ?(.*)$/;
  const RE_LIST = /^( *)([-*+]|\d{1,9}[.)])\s+(.*)$/;
  const RE_TABLE_SEP = /^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$/;

  function splitRow(line) {
    let l = line.trim();
    if (l.startsWith('|')) l = l.slice(1);
    if (l.endsWith('|') && !l.endsWith('\\|')) l = l.slice(0, -1);
    const cells = [];
    let cur = '';
    let inCode = false;
    for (let i = 0; i < l.length; i++) {
      const ch = l[i];
      if (ch === '\\' && l[i + 1] === '|') { cur += '|'; i++; continue; }
      if (ch === '`') inCode = !inCode;
      if (ch === '|' && !inCode) { cells.push(cur.trim()); cur = ''; continue; }
      cur += ch;
    }
    cells.push(cur.trim());
    return cells;
  }

  function isBlockStart(line) {
    return RE_FENCE.test(line) || RE_HEADING.test(line) || RE_HR.test(line) ||
      RE_QUOTE.test(line) || RE_LIST.test(line);
  }

  // Renders the list starting at lines[i]; returns [html, nextIndex].
  function renderList(lines, i, opts) {
    const first = lines[i].match(RE_LIST);
    const baseIndent = first[1].length;
    const ordered = /\d/.test(first[2]);
    const start = ordered ? parseInt(first[2], 10) : 1;
    const items = [];
    let cur = null;
    while (i < lines.length) {
      const line = lines[i];
      const m = line.match(RE_LIST);
      if (m && m[1].length === baseIndent && /\d/.test(m[2]) === ordered) {
        cur = { lines: [m[3]] };
        items.push(cur);
        i++;
        continue;
      }
      if (line.trim() === '') {
        // A blank line ends the list unless the next line continues it.
        const next = lines[i + 1];
        if (next !== undefined && (next.match(/^ */)[0].length > baseIndent ||
            ((next.match(RE_LIST) || [])[1] || '').length === baseIndent && RE_LIST.test(next))) {
          cur.lines.push('');
          i++;
          continue;
        }
        break;
      }
      const indent = line.match(/^ */)[0].length;
      if (indent > baseIndent || (!isBlockStart(line) && cur)) {
        // Nested content or lazy continuation: dedent relative to the item.
        cur.lines.push(line.slice(Math.min(indent, baseIndent + 2)));
        i++;
        continue;
      }
      break;
    }
    const tag = ordered ? 'ol' : 'ul';
    const startAttr = ordered && start !== 1 ? ` start="${start}"` : '';
    const body = items.map(it => {
      let text = it.lines.join('\n');
      let prefix = '';
      const task = text.match(/^\[([ xX])\]\s+/);
      if (task) {
        prefix = `<input type="checkbox" disabled${task[1] === ' ' ? '' : ' checked'}> `;
        text = text.slice(task[0].length);
      }
      let inner = renderBlocks(text.split('\n'), opts);
      // Tight item: drop the single wrapping paragraph.
      inner = inner.replace(/^<p>([\s\S]*?)<\/p>/, '$1');
      return `<li${task ? ' class="md-task"' : ''}>${prefix}${inner}</li>`;
    }).join('');
    return [`<${tag}${startAttr}>${body}</${tag}>`, i];
  }

  function renderBlocks(lines, opts) {
    const out = [];
    let i = 0;
    while (i < lines.length) {
      const line = lines[i];

      if (line.trim() === '') { i++; continue; }

      // Fenced code.
      const fence = line.match(RE_FENCE);
      if (fence) {
        const marker = fence[1];
        const buf = [];
        i++;
        while (i < lines.length && !new RegExp(`^ {0,3}${marker[0]}{${marker.length},}\\s*$`).test(lines[i])) {
          buf.push(lines[i]);
          i++;
        }
        i++; // closing fence (or end of input)
        const lang = fence[2] ? ` class="language-${escapeHtml(fence[2])}"` : '';
        out.push(`<pre><code${lang}>${escapeHtml(buf.join('\n'))}</code></pre>`);
        continue;
      }

      // Indented code (4 spaces or a tab), only outside paragraphs.
      if (/^( {4}|\t)/.test(line)) {
        const buf = [];
        while (i < lines.length && (/^( {4}|\t)/.test(lines[i]) || lines[i].trim() === '')) {
          buf.push(lines[i].replace(/^( {4}|\t)/, ''));
          i++;
        }
        while (buf.length && buf[buf.length - 1].trim() === '') buf.pop();
        out.push(`<pre><code>${escapeHtml(buf.join('\n'))}</code></pre>`);
        continue;
      }

      const heading = line.match(RE_HEADING);
      if (heading) {
        const level = heading[1].length;
        out.push(`<h${level}>${renderInline(heading[2] || '', opts)}</h${level}>`);
        i++;
        continue;
      }

      if (RE_HR.test(line)) { out.push('<hr>'); i++; continue; }

      if (RE_QUOTE.test(line)) {
        const buf = [];
        while (i < lines.length && lines[i].trim() !== '') {
          const q = lines[i].match(RE_QUOTE);
          buf.push(q ? q[1] : lines[i]);
          i++;
        }
        out.push(`<blockquote>${renderBlocks(buf, opts)}</blockquote>`);
        continue;
      }

      if (RE_LIST.test(line)) {
        const [html, next] = renderList(lines, i, opts);
        out.push(html);
        i = next;
        continue;
      }

      // Table: header row, separator row, body rows.
      if (line.includes('|') && i + 1 < lines.length && RE_TABLE_SEP.test(lines[i + 1]) &&
          lines[i + 1].includes('-')) {
        const header = splitRow(line);
        const aligns = splitRow(lines[i + 1]).map(c =>
          c.startsWith(':') && c.endsWith(':') ? 'center' : c.endsWith(':') ? 'right' : c.startsWith(':') ? 'left' : '');
        i += 2;
        const rows = [];
        while (i < lines.length && lines[i].trim() !== '' && lines[i].includes('|')) {
          rows.push(splitRow(lines[i]));
          i++;
        }
        const cell = (tag, c, k) => {
          const a = aligns[k] ? ` style="text-align:${aligns[k]}"` : '';
          return `<${tag}${a}>${renderInline(c || '', opts)}</${tag}>`;
        };
        const thead = `<thead><tr>${header.map((c, k) => cell('th', c, k)).join('')}</tr></thead>`;
        const tbody = rows.length
          ? `<tbody>${rows.map(r => `<tr>${header.map((_, k) => cell('td', r[k], k)).join('')}</tr>`).join('')}</tbody>`
          : '';
        out.push(`<div class="md-table-wrap"><table>${thead}${tbody}</table></div>`);
        continue;
      }

      // Paragraph: until a blank line or another block.
      const buf = [line];
      i++;
      while (i < lines.length && lines[i].trim() !== '' && !isBlockStart(lines[i]) &&
             !(lines[i].includes('|') && i + 1 < lines.length && RE_TABLE_SEP.test(lines[i + 1]) && lines[i + 1].includes('-'))) {
        buf.push(lines[i]);
        i++;
      }
      // Hard break: two trailing spaces or a trailing backslash.
      const html = buf.map((l, k) => {
        const last = k === buf.length - 1;
        const hard = !last && (/ {2,}$/.test(l) || /\\$/.test(l));
        const txt = renderInline(l.replace(/\\$/, '').trim(), opts);
        return hard ? txt + '<br>' : txt;
      }).join('\n');
      out.push(`<p>${html}</p>`);
    }
    return out.join('\n');
  }

  // Markdown → safe HTML. `opts.issueUrl(n)` (optional) builds the URL of `#n`.
  function renderMarkdown(src, opts) {
    if (src == null || String(src).trim() === '') return '';
    const text = String(src)
      .replace(/\r\n?/g, '\n')
      .replace(/<!--[\s\S]*?-->/g, ''); // HTML comments are invisible on GitHub too
    return renderBlocks(text.split('\n'), opts || {});
  }

  globalThis.TrackingMarkdown = { renderMarkdown };
})();
