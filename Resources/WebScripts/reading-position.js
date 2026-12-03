const root = document.scrollingElement;
const targets = ['.readerChapterContent_container', '.readerChapterContent', '.renderTargetContainer',
    '.wr_horizontalReader_app_content', '.wr_horizontalReader'];

const isVisible = element => {
    if (!element || element.getClientRects().length === 0) return false;
    const style = getComputedStyle(element);
    return style.display !== 'none' && style.visibility !== 'hidden' && Number(style.opacity) > 0;
};

const isReaderLoading = () => {
    const loader = document.querySelector('.readerChapterContentLoading');
    if (loader && isVisible(loader)) return true;
    const target = document.querySelector('.wr_horizontalReader .renderTargetContainer');
    return Boolean(target && getComputedStyle(target).display === 'none');
};

if (action === 'isLoading') {
    return isReaderLoading();
}

if (action === 'capture') {
    // shortcut: keep canvas pages alive until WeRead exposes a stable page locator,
    // unless the reader is stuck in its loading/prerender state.
    if (document.querySelector('.wr_horizontalReader canvas') && !isReaderLoading()) {
        return { retain: true };
    }
    const positions = [];
    for (const selector of ['', ...targets]) {
        const element = selector ? document.querySelector(selector) : root;
        if (element && (element.scrollLeft || element.scrollTop)) {
            positions.push([selector, element.scrollLeft, element.scrollTop]);
        }
    }
    return { positions };
}

const url = location.href;
const inputEvents = ['pointerdown', 'wheel', 'touchstart', 'keydown'];
return await new Promise(resolve => {
    const deadline = performance.now() + 2500;
    let timer;
    const pending = positions.filter(([selector, x, y]) =>
        (selector === '' || targets.includes(selector)) && Number.isFinite(x) && Number.isFinite(y));
    function finish() {
        clearTimeout(timer);
        for (const type of inputEvents) removeEventListener(type, finish, true);
        resolve();
    }
    function restore() {
        if (location.href !== url || performance.now() >= deadline || pending.length === 0) {
            finish();
            return;
        }
        for (let i = pending.length - 1; i >= 0; i--) {
            const [selector, x, y] = pending[i];
            const element = selector ? document.querySelector(selector) : root;
            if (!element) continue;
            // Respect a position already restored by the website.
            if (element.scrollLeft || element.scrollTop) {
                pending.splice(i, 1);
                continue;
            }
            if (Math.abs(x) > element.scrollWidth - element.clientWidth ||
                Math.abs(y) > element.scrollHeight - element.clientHeight) continue;
            element.scrollTo({ left: x, top: y, behavior: 'instant' });
            if (Math.abs(element.scrollLeft - x) < 1 && Math.abs(element.scrollTop - y) < 1) {
                pending.splice(i, 1);
            }
        }
        if (pending.length) timer = setTimeout(restore, 80);
        else finish();
    }
    for (const type of inputEvents) addEventListener(type, finish, { capture: true, once: true });
    restore();
});
