import { describe, it } from 'node:test';
import assert from 'node:assert/strict';

// markdown.js is a classic browser script; importing it in Node (ESM) just executes
// it and leaves globalThis.TrackingMarkdown set by its IIFE.
await import(new URL('../public/tracking/markdown.js', import.meta.url));
const { renderMarkdown } = globalThis.TrackingMarkdown;

const md = (s, opts) => renderMarkdown(s, opts);

describe('renderMarkdown', () => {
  it('should return an empty string for an empty body', () => {
    assert.equal(md(''), '');
    assert.equal(md(null), '');
    assert.equal(md('  \n '), '');
  });

  it('should render headings, paragraphs and emphasis', () => {
    assert.equal(md('## Contexte'), '<h2>Contexte</h2>');
    assert.equal(md('un **gras**, un *italique*, un ~~barré~~'),
      '<p>un <strong>gras</strong>, un <em>italique</em>, un <del>barré</del></p>');
    assert.equal(md('a\n\nb'), '<p>a</p>\n<p>b</p>');
  });

  it('should not treat snake_case identifiers as emphasis', () => {
    assert.equal(md('use load_quick_add_items here'), '<p>use load_quick_add_items here</p>');
  });

  it('should render inline and fenced code literally', () => {
    assert.equal(md('call `a<b> **c**`'), '<p>call <code>a&lt;b&gt; **c**</code></p>');
    assert.equal(md('```dart\nfinal x = a < b;\n**no**\n```'),
      '<pre><code class="language-dart">final x = a &lt; b;\n**no**</code></pre>');
  });

  it('should render bullet, ordered, nested and task lists', () => {
    assert.equal(md('- a\n- b'), '<ul><li>a</li><li>b</li></ul>');
    assert.equal(md('3. a\n4. b'), '<ol start="3"><li>a</li><li>b</li></ol>');
    assert.equal(md('- a\n  - b\n- c'), '<ul><li>a\n<ul><li>b</li></ul></li><li>c</li></ul>');
    assert.equal(md('- [x] done\n- [ ] todo'),
      '<ul><li class="md-task"><input type="checkbox" disabled checked> done</li>' +
      '<li class="md-task"><input type="checkbox" disabled> todo</li></ul>');
  });

  it('should render blockquotes, rules and tables', () => {
    assert.equal(md('> cité'), '<blockquote><p>cité</p></blockquote>');
    assert.equal(md('---'), '<hr>');
    assert.equal(md('| A | B |\n| --- | :-: |\n| `x\\|y` | 2 |'),
      '<div class="md-table-wrap"><table><thead><tr><th>A</th><th style="text-align:center">B</th></tr></thead>' +
      '<tbody><tr><td><code>x|y</code></td><td style="text-align:center">2</td></tr></tbody></table></div>');
  });

  it('should render https links, autolinks and bare URLs', () => {
    const a = url => `<a href="${url}" target="_blank" rel="noopener noreferrer">`;
    assert.equal(md('[doc](https://x.dev/a?b=1&c=2)'), `<p>${a('https://x.dev/a?b=1&amp;c=2')}doc</a></p>`);
    assert.equal(md('<https://x.dev>'), `<p>${a('https://x.dev')}https://x.dev</a></p>`);
    assert.equal(md('voir https://x.dev/p.'), `<p>voir ${a('https://x.dev/p')}https://x.dev/p</a>.</p>`);
  });

  it('should keep balanced parentheses in link URLs', () => {
    assert.equal(md('[a](https://x.dev/a_(b))'),
      '<p><a href="https://x.dev/a_(b)" target="_blank" rel="noopener noreferrer">a</a></p>');
  });

  it('should keep character references written in the body', () => {
    assert.equal(md('x &amp; y &copy; &#233;'), '<p>x &amp; y &copy; &#233;</p>');
  });

  it('should link issue references only when issueUrl is given', () => {
    assert.equal(md('Dépend de #12'), '<p>Dépend de #12</p>');
    assert.equal(md('Dépend de #12', { issueUrl: n => `https://github.com/o/r/issues/${n}` }),
      '<p>Dépend de <a href="https://github.com/o/r/issues/12" target="_blank" rel="noopener noreferrer">#12</a></p>');
  });

  it('should drop HTML comments and keep <br> as a line break', () => {
    assert.equal(md('<!-- template -->\nTexte<br>suite'), '<p>Texte<br>suite</p>');
  });

  describe('security', () => {
    it('should escape raw HTML instead of emitting it', () => {
      const out = md('<img src=x onerror=alert(1)> <script>alert(1)</script>');
      assert.ok(!/<img|<script/i.test(out), out);
      assert.ok(out.includes('&lt;img src=x onerror=alert(1)&gt;'));
    });

    it('should refuse non-http(s) link targets', () => {
      for (const url of ['javascript:alert(1)', 'data:text/html,x', 'JaVaScRiPt:alert(1)', '//evil.dev']) {
        const out = md(`[clic](${url})`);
        assert.ok(!out.includes('<a '), `${url} → ${out}`);
      }
    });

    it('should not let a URL break out of the href attribute', () => {
      const out = md('[x](https://a.dev/"onmouseover="alert(1))');
      assert.ok(!/href="[^"]*"\s*onmouseover/i.test(out), out);
      const bare = md('https://a.dev/"><img src=x onerror=alert(1)>');
      assert.ok(!/<img/i.test(bare), bare);
    });

    it('should not turn a character reference into markup or a javascript link', () => {
      assert.equal(md('&lt;img src=x&gt;'), '<p>&lt;img src=x&gt;</p>');
      assert.ok(!md('[x](&#106;avascript:alert(1))').includes('<a '));
    });

    it('should escape HTML inside table cells, headings and list items', () => {
      const out = md('# <b>t</b>\n\n- <svg onload=alert(1)>\n\n| <i>h</i> |\n| - |\n| <u>c</u> |');
      assert.ok(!/<(b|svg|i|u)[\s>]/i.test(out), out);
    });
  });
});
