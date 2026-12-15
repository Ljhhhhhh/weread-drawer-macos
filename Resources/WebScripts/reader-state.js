((readPageInfo, trackChapter) => {
    try {
        const overlaySelectors = '.readerNotePanel, .readerSearch, .wr_mask, .reader_dialog, .readerReviewDetail, .reader_float_panel, .reader_toolbar_container, .wr_selection';
        const visible = el => {
            if (!el || !el.getClientRects().length) return false;
            const style = getComputedStyle(el);
            return style.visibility !== 'hidden' && Number(style.opacity) > 0;
        };
        const anyVisible = selector => Array.from(document.querySelectorAll(selector)).some(visible);
        // 目录由原生按钮同步控制，不能让延迟上报的目录状态阻塞关闭后的第一下滚轮。
        const overlayOpen = () => anyVisible(overlaySelectors) || !!window.getSelection()?.toString().trim();
        const blocked = () => overlayOpen() || anyVisible('.readerCatalog');
        let last = '', pending = false;
        const schedule = () => {
            if (pending) return;
            pending = true;
            setTimeout(report, 100);
        };
        const chapterStatus = trackChapter(schedule, blocked);
        function report() {
            pending = false;
            try {
                const horizontal = !!document.querySelector('.wr_horizontalReader');
                const paginated = horizontal || !document.querySelector('.readerChapterContent, .renderTargetContainer, .reader_pdfViewer');
                const overlay = overlayOpen();
                const pageInfo = readPageInfo();
                document.documentElement.toggleAttribute('data-drawer-chapter', !!pageInfo?.[1]);
                const reading = location.pathname.startsWith('/web/reader/') && !overlay && !anyVisible('.readerCatalog') &&
                    !anyVisible('.readerChapterContentLoading,.reader_pdfViewer_loading,.reader_pdfViewer_error,.reader_flyleaf_container,.horizontalReaderCoverPage,.wr_horizontal_reader_needPay_container,.horizontal_reader_back_cover_wrapper') &&
                    (horizontal ? anyVisible('.renderTargetContainer canvas,.renderTargetContainer [data-wr-role=text]') :
                    anyVisible('.reader_pdf_page canvas,.readerChapterContent canvas,.readerChapterContent [data-wr-role=text],.readerChapterContent p'));
                let detail = '';
                if (horizontal) {
                    try { detail = chapterStatus(reading); } catch {}
                    const pager = document.querySelector('.renderTarget_pager');
                    if (pager) {
                        if (detail && !/\d+\s*\/\s*\d+/.test(pager.textContent)) pager.dataset.drawerStatus = detail;
                        else delete pager.dataset.drawerStatus;
                    }
                }
                const state = { paginated, overlay, pageInfo, reading, detail, path: location.pathname };
                const key = JSON.stringify(state);
                if (key === last) return;
                last = key;
                window.webkit?.messageHandlers?.readerState?.postMessage(state);
            } catch {}
        }
        new MutationObserver(schedule).observe(document.documentElement, { subtree: true, childList: true, characterData: true, attributes: true, attributeFilter: ['class', 'style'] });
        document.addEventListener('scroll', () => {
            if (!pending && document.querySelector('.reader_pdfViewer, .reader_pdf_tool_content_navigator_input')) schedule();
        }, true);
        document.addEventListener('focusout', schedule);
        document.addEventListener('selectionchange', schedule);
        window.addEventListener('resize', schedule);
        // 页边轻点。划线、拖选、双击和弹层交给网页，保留中央的阅读工具操作。
        const edgeAt = (x, y) => {
            if (y < 36 || y > innerHeight - 64) return 0;
            const edge = Math.min(innerWidth * .18, 96);
            if (x >= edge && x <= innerWidth - edge) return 0;
            const canvases = document.querySelectorAll('.wr_horizontalReader .wr_canvasContainer canvas');
            if (x < edge && x < canvases[0]?.getBoundingClientRect().left) return -1;
            if (x > innerWidth - edge && x > canvases[canvases.length - 1]?.getBoundingClientRect().right) return 1;
            return 0;
        };
        let start, clickTimer, hovered;
        document.addEventListener('pointermove', event => {
            const area = !event.buttons && event.target.closest?.('.wr_horizontalReader .renderTargetContainer');
            const next = area && edgeAt(event.clientX, event.clientY) ? area : null;
            if (next === hovered) return;
            hovered?.removeAttribute('data-drawer-edge');
            hovered = next;
            hovered?.setAttribute('data-drawer-edge', '');
        }, { passive: true });
        document.addEventListener('pointerdown', e => {
            clearTimeout(clickTimer);
            start = !blocked() && e.button === 0 ? { x: e.clientX, y: e.clientY, time: performance.now() } : null;
        }, true);
        document.addEventListener('click', event => {
            const target = event.target;
            if (!start || !event.isTrusted || event.detail !== 1 || event.defaultPrevented ||
                event.metaKey || event.shiftKey || event.altKey || event.ctrlKey ||
                performance.now() - start.time > 350 || Math.hypot(event.clientX - start.x, event.clientY - start.y) > 5 ||
                !target.closest?.('.wr_horizontalReader .renderTargetContainer') ||
                target.closest('a,button,input,textarea,[contenteditable=true],[role=button],.readerControls,.renderTarget_pager,.readerFooter,.readerCatalog,.wr_underline') ||
                blocked()) return;
            const direction = edgeAt(event.clientX, event.clientY);
            if (!direction) return;
            const next = direction > 0;
            const button = document.querySelector('.renderTarget_pager_button' + (next ? '_right' : ':not(.renderTarget_pager_button_right)'));
            if (!visible(button) || button.disabled || button.getAttribute('aria-disabled') === 'true') return;
            clickTimer = setTimeout(() => {
                if (visible(button) && !blocked() && !event.defaultPrevented) button.click();
            }, 205);
        });
        report();
    } catch {}
})
