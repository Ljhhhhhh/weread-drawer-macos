try {
    const label = forward ? '下一页' : '上一页';
    const isVisible = el => {
        if (!el.isConnected || el.getClientRects().length === 0) return false;
        const style = getComputedStyle(el);
        return style.visibility !== 'hidden' && style.display !== 'none' && style.pointerEvents !== 'none';
    };
    const button = document.querySelector(forward
        ? '.renderTarget_pager_button_right'
        : '.renderTarget_pager_button:not(.renderTarget_pager_button_right)');
    if (button && isVisible(button) && !button.disabled && button.getAttribute('aria-disabled') !== 'true') {
        button.click();
        return 'clicked';
    }
    const candidates = document.querySelectorAll('button, a, div, span');
    for (let i = candidates.length - 1; i >= 0; i--) {
        const el = candidates[i];
        if (el.children.length <= 1 && el.textContent && el.textContent.trim() === label && isVisible(el)) {
            el.click();
            return 'clicked';
        }
    }
    if (document.querySelector('.wr_horizontalReader')) {
        const key = forward ? 'ArrowRight' : 'ArrowLeft';
        const keyCode = forward ? 39 : 37;
        for (const type of ['keydown', 'keyup']) {
            document.dispatchEvent(new KeyboardEvent(type, { key, code: key, keyCode, which: keyCode, bubbles: true }));
        }
        return 'key';
    }
    window.scrollBy({ top: (forward ? 1 : -1) * window.innerHeight * 0.85, behavior: 'smooth' });
    return 'scroll';
} catch (e) {
    return 'error';
}
