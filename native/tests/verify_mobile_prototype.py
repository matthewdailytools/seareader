"""Run the local reader prototype in disposable Chromium profiles."""
import argparse
from pathlib import Path
import re
import subprocess
import tempfile

SCENARIO = """
<script>
try {
  const get = selector => document.querySelector(selector);
  const click = selector => {
    const el = get(selector);
    if (!el || el.disabled) throw Error('Unavailable ' + selector);
    el.click();
  };
  const expect = (actual, expected) => {
    if (actual !== expected) throw Error('Expected ' + expected + ', saw ' + actual);
  };
  const pages = expected => {
    expect([...document.querySelectorAll('.demo-page[data-page]')].map(el => el.dataset.page).join(), expected);
    expect(get('.demo-folio [data-value="页码"]').textContent, expected.replace(',', '–') + ' / 4');
  };
  const key = key => document.body.dispatchEvent(new KeyboardEvent('keydown', {key, bubbles:true}));
  const finish = label => expect(get('.demo-folio [data-action="finish"]').getAttribute('aria-label'), label);
  const tablet = '[data-action="device"][data-value="平板"]';
  const phone = '[data-action="device"][data-value="手机"]';
  click('[data-platform="PLATFORM"]');
  click('[data-action="open"][data-id="1"]');
  pages('2');
  click(tablet);
  pages('1,2');
  expect(get('.demo-folio [data-action="previous"]').disabled, true);
  key('ArrowLeft');
  click(phone);
  pages('2');
  click(tablet);
  click('.demo-folio [data-value="页码"]');
  click('[data-action="jump"][data-id="4"]');
  pages('3,4');
  click(phone);
  pages('4');
  click('[data-action="return"]');
  pages('2');
  click('[data-action="toggle-tools"]');
  click(tablet);
  click('.demo-folio [data-action="next"]');
  pages('3,4');
  key('ArrowRight');
  pages('3,4');
  finish('标为读完');
  click('.demo-folio [data-action="previous"]');
  pages('1,2');
  key('ArrowRight');
  click('.demo-folio [data-action="finish"]');
  finish('已读完');
  expect(get('.demo-folio [data-action="finish"]').disabled, true);
  click('[data-action="toggle-tools"]');
  click('[data-action="panel"][data-value="更多"]');
  click('[data-action="start-round"]');
  pages('1,2');
  click(phone);
  for (let i=1; i<=3; i++) click('.demo-folio [data-action="next"]');
  pages('4');
  const bounds = get('.demo-folio [data-action="finish"]').getBoundingClientRect();
  expect(Math.min(bounds.width, bounds.height) >= ('PLATFORM' === 'ios' ? 44 : 48), true);
  finish('PLATFORM' === 'ios' ? '结束本轮重读' : '完成重读');
  click('.demo-folio [data-action="finish"]');
  finish('已读完');
  click('[data-action="toggle-tools"]');
  click('[data-action="panel"][data-value="更多"]');
  expect(get('.demo-panel').textContent.includes('已重读 1 轮'), true);
  document.body.textContent = 'PASS';
} catch (error) { document.body.textContent = 'FAIL ' + error.message; }
</script>
"""


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("chromium", type=Path)
    args = parser.parse_args()
    source = (Path(__file__).resolve().parents[2] / "SeaReader-四端原型.html").read_text()
    for platform in ("ios", "android"):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            page = root / "reader.html"
            page.write_text(source.replace("</html>", SCENARIO.replace("PLATFORM", platform) + "</html>"))
            result = subprocess.run([args.chromium, "--headless", "--disable-gpu", "--disable-background-networking",
                                     "--window-size=1280,1000", f"--user-data-dir={root / 'profile'}",
                                     "--dump-dom", page.as_uri()], capture_output=True, text=True, check=True, timeout=45)
            match = re.search(r"<body[^>]*>(PASS|FAIL [^<]*)\s*</body>", result.stdout)
            if not match or match[1] != "PASS":
                raise RuntimeError(f"{platform}: {match[1] if match else 'scenario did not finish'}")
            print(f"{platform} spread navigation, finish and reread passed")


if __name__ == "__main__":
    main()
