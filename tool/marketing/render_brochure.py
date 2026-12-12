"""Renders docs/marketing/brochure/brochure.html to a print PDF and PNG previews.

    python3 tool/marketing/render_brochure.py                    # QR slot left as a placeholder
    python3 tool/marketing/render_brochure.py --url https://...  # QR + link filled in (pip install qrcode)

Outputs in docs/marketing/brochure/: Panarivu-brochure.pdf (A4 landscape, 2 pages: outside,
inside; print double-sided, flip on short edge, tri-fold) and outside.png / inside.png.
Needs Node with Playwright (pre-installed in the dev container).
"""
import argparse, base64, io, os, subprocess, sys, tempfile

HERE = os.path.join('docs', 'marketing', 'brochure')
SRC = os.path.join(HERE, 'brochure.html')

JS = r"""
const { chromium } = require('playwright');
(async () => {
  const [src, pdf, out1, out2] = process.argv.slice(2);
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 1123, height: 794 }, deviceScaleFactor: 2 });
  await p.goto('file://' + src, { waitUntil: 'load' });
  await p.evaluate(() => document.fonts.ready);
  await p.pdf({ path: pdf, width: '297mm', height: '210mm', printBackground: true });
  const sheets = await p.$$('.sheet');
  await sheets[0].screenshot({ path: out1 });
  await sheets[1].screenshot({ path: out2 });
  await b.close();
})();
"""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--url', help='download link for the QR code and text')
    a = ap.parse_args()
    html = open(SRC, encoding='utf-8').read()
    if a.url:
        try:
            import qrcode
        except ImportError:
            sys.exit('pip install qrcode  (needed for --url)')
        buf = io.BytesIO()
        qrcode.make(a.url, border=1).save(buf, format='PNG')
        img = '<img alt="QR code" src="data:image/png;base64,' + base64.b64encode(buf.getvalue()).decode() + '">'
        html = html.replace('{{QR}}', img).replace('{{URL_TEXT}}', a.url.replace('https://', ''))
    else:
        html = html.replace('{{QR}}', 'QR code<br>goes here').replace(
            '{{URL_TEXT}}', 'Add the download link before printing.')
    # Temp file next to the source so the relative asset paths still resolve.
    fd, tmp = tempfile.mkstemp(suffix='.html', dir=HERE)
    with os.fdopen(fd, 'w', encoding='utf-8') as f:
        f.write(html)
    js = tempfile.NamedTemporaryFile('w', suffix='.js', delete=False)
    js.write(JS); js.close()
    try:
        subprocess.run(['node', js.name, os.path.abspath(tmp), os.path.join(HERE, 'Panarivu-brochure.pdf'),
                        os.path.join(HERE, 'outside.png'), os.path.join(HERE, 'inside.png')], check=True)
    finally:
        os.remove(tmp); os.remove(js.name)
    print('Wrote', os.path.join(HERE, 'Panarivu-brochure.pdf'))


if __name__ == '__main__':
    main()
