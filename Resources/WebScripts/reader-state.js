(readPageInfo => {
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
                const pageInfo = readPageInfo();
                const key = JSON.stringify([paginated, overlay, pageInfo]);
                if (key === last) return;
                last = key;
                window.webkit?.messageHandlers?.readerState?.postMessage({ paginated, overlay, pageInfo });
            } catch (e) {}
        };
        const schedule = () => {
            if (pending) return;
            pending = true;
            setTimeout(report, 150);
        };
        new MutationObserver(schedule).observe(document.documentElement, { subtree: true, childList: true, characterData: true, attributes: true, attributeFilter: ['class', 'style'] });
        // PDF 滚动时 WebKit 更新的是 input.value 属性，不一定产生 DOM 变更。
        document.addEventListener('scroll', () => {
            if (!pending && document.querySelector('.reader_pdfViewer, .reader_pdf_tool_content_navigator_input')) schedule();
        }, true);
        document.addEventListener('focusout', event => {
            if (event.target.matches?.('.reader_pdf_tool_content_navigator_input')) schedule();
        });
        window.addEventListener('resize', schedule);
        report();
    } catch (e) {}
})
