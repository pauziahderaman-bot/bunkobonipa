import Foundation

enum ReaderScript {
    static let source = #"""
(function () {
  try {
    if (window.__bb) return;
    var d = document;
    function post(o) { try { window.webkit.messageHandlers.bb.postMessage(o); } catch (e) {} }
    var head = d.head || d.documentElement;

    var meta = d.querySelector('meta[name=viewport]');
    if (!meta) { meta = d.createElement('meta'); meta.setAttribute('name', 'viewport'); head.appendChild(meta); }
    meta.setAttribute('content', 'width=device-width, initial-scale=1, viewport-fit=cover');

    var style = d.createElement('style');
    style.setAttribute('id', 'bb-style');
    head.appendChild(style);

    function mode() {
      var cs = getComputedStyle(d.documentElement);
      var cb = d.body ? getComputedStyle(d.body) : cs;
      var wb = cb.writingMode || cb.webkitWritingMode || '';
      var wh = cs.writingMode || cs.webkitWritingMode || '';
      if (wb.indexOf('vertical') === 0) return wb;
      if (wh.indexOf('vertical') === 0) return wh;
      return '';
    }
    function se() { return d.scrollingElement || d.documentElement; }
    function span() {
      var e = se();
      return mode() ? (e.scrollWidth - e.clientWidth) : (e.scrollHeight - e.clientHeight);
    }
    function pos() {
      var e = se();
      return mode() ? Math.abs(e.scrollLeft) : e.scrollTop;
    }
    function getProgress() {
      var m = span();
      if (m <= 1) return 0;
      return Math.max(0, Math.min(1, pos() / m));
    }
    function setProgress(p) {
      var e = se(), m = span();
      if (m <= 0) return;
      var v = p * m, w = mode();
      if (w) { e.scrollLeft = (w.indexOf('rl') >= 0) ? -v : v; }
      else { e.scrollTop = v; }
    }

    var touched = false, last = -1, timer = null;
    d.addEventListener('touchstart', function () { touched = true; }, { passive: true });
    window.addEventListener('scroll', function () {
      if (timer) return;
      timer = setTimeout(function () {
        timer = null;
        var p = getProgress();
        if (Math.abs(p - last) > 0.002) { last = p; post({ t: 'progress', p: p }); }
      }, 300);
    }, { passive: true });

    d.addEventListener('click', function (e) {
      var a = (e.target && e.target.closest) ? e.target.closest('a[href]') : null;
      if (a) return;
      post({ t: 'tap' });
    });

    var nb = null;
    function ensureNext(show) {
      if (!d.body) return;
      if (!nb) {
        nb = d.createElement('div');
        nb.setAttribute('id', 'bb-next');
        nb.textContent = 'Next chapter \u203A';
        nb.setAttribute('style', 'display:block;writing-mode:horizontal-tb;text-align:center;' +
          'font:600 16px -apple-system,sans-serif;padding:28px 16px;margin:40px auto 80px;' +
          'opacity:.55;-webkit-user-select:none;');
        nb.addEventListener('click', function (e) { e.stopPropagation(); post({ t: 'next' }); });
        d.body.appendChild(nb);
      }
      nb.style.display = show ? 'block' : 'none';
    }

    window.__bb = {
      apply: function (o) {
        var css = 'html{-webkit-text-size-adjust:' + o.fontScale + '% !important;text-size-adjust:' + o.fontScale + '% !important;}';
        css += 'html,body{background:' + o.bg + ' !important;color:' + o.fg + ' !important;}';
        css += 'body *{color:inherit !important;}';
        css += 'a,a *{color:' + o.link + ' !important;}';
        if (o.lineHeight > 0) css += 'body,body p,body div,body span{line-height:' + o.lineHeight + ' !important;}';
        if (o.font) css += 'html,body,body *{font-family:' + o.font + ' !important;}';
        css += 'img{max-width:100vw !important;max-height:100vh !important;object-fit:contain;}';
        style.textContent = css;
        ensureNext(o.hasNext);
      },
      restore: function (p) { setProgress(p); },
      restoreLate: function (p) { if (!touched) setProgress(p); },
      progress: getProgress
    };
  } catch (err) {}
})();
"""#
}
