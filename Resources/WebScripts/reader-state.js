(() => {
    try {
        const overlaySelectors = '.readerNotePanel, .readerSearch, .wr_mask, .reader_dialog, .readerReviewDetail, .reader_float_panel';
        const visible = el => {
            if (!el || el.getClientRects().length === 0) return false;
            const style = getComputedStyle(el);
            return style.display !== 'none' && style.visibility !== 'hidden' && Number(style.opacity) > 0;
        };
        let last = '';
        let pending = false;
        const report = () => {
            pending = false;
            try {
                const paginated = !document.querySelector('.readerChapterContent, .renderTargetContainer') || !!document.querySelector('.wr_horizontalReader');
                const overlay = Array.from(document.querySelectorAll(overlaySelectors)).some(visible);
                const key = paginated + ':' + overlay;
                if (key === last) return;
                last = key;
                window.webkit?.messageHandlers?.readerState?.postMessage({ paginated, overlay });
            } catch (e) {}
        };
        const schedule = () => {
            if (pending) return;
            pending = true;
            setTimeout(report, 150);
        };
        new MutationObserver(schedule).observe(document.documentElement, { subtree: true, childList: true, attributes: true, attributeFilter: ['class', 'style'] });
        report();
    } catch (e) {}
})();
