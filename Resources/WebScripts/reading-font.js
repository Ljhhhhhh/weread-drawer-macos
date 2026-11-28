const isReader = () => location.origin === 'https://weread.qq.com' && location.pathname.startsWith('/web/reader/');
if (!isReader()) return 'unsupported';

const state = window.__weReadDrawerFont ??= { request: 0 };
state.request = request;
const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
const current = () => state.request === request && isReader();
const isPDF = () => document.querySelector('.reader_pdfViewer, .reader_pdf_page');
if (!fontName && !state.style) return 'applied';

const deadline = Date.now() + 8000;
while (current() && !isPDF() && typeof window.onresize !== 'function' && Date.now() < deadline) {
    await wait(150);
}
await state.resize;
if (!current()) return 'superseded';
if (isPDF() || typeof window.onresize !== 'function') return 'unsupported';

const horizontal = document.querySelector('.wr_horizontalReader');
const renderTarget = document.getElementById('renderTargetContent');
const widthProbe = renderTarget?.closest('.renderTargetContainer')?.previousElementSibling;
if (!horizontal && !widthProbe) return 'unsupported';
if (state.fontName === fontName) return 'applied';

const alias = 'WeReadDrawerLocal' + request;
let face;
if (fontName) {
    try {
        face = await new FontFace(alias, 'local(' + CSS.escape(fontName) + ')').load();
    } catch {}
}
if (!current()) return 'superseded';

const hadOverride = Boolean(state.style);
state.style?.remove();
if (state.face) document.fonts.delete(state.face);
state.style = null;
state.face = face;
state.fontName = face ? fontName : '';
if (face) {
    document.fonts.add(face);
    const style = document.createElement('style');
    // These are the reader's text selectors, including the DOM it uses to measure canvas text.
    style.textContent = 'body.wr_page_reader :is([data-wr-role="text"], .chapterTitle) { font-family: ' + alias + ', serif !important; }';
    document.head.append(style);
    state.style = style;
}

if (face || hadOverride) {
    if (horizontal) {
        window.dispatchEvent(new Event('resize'));
    } else {
        // The scrolling reader only rebuilds its canvas when its measured width changes.
        state.resize = (async () => {
            const width = widthProbe.style.getPropertyValue('width');
            const priority = widthProbe.style.getPropertyPriority('width');
            const scroll = window.scrollY;
            widthProbe.style.setProperty('width', (widthProbe.offsetWidth + 1) + 'px', 'important');
            try {
                window.dispatchEvent(new Event('resize'));
                await wait(350);
            } finally {
                widthProbe.style.setProperty('width', width, priority);
                window.dispatchEvent(new Event('resize'));
                if (current()) window.scrollTo(window.scrollX, scroll);
            }
        })();
        await state.resize;
    }
}
return fontName && !face ? 'fallback' : 'applied';
