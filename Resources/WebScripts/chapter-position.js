// 微信读书会预排下一章，并在同一画布内重绘正文。只比对本章行的位置，
// 不按点击累计页数，不保留文字、图像或跨文档记录。
((schedule, blocked) => {
    const layouts = new Map();
    const normalize = text => (text || '').replace(/\s+/g, '');
    let measured, refresh;

    function measure() {
        const el = document.getElementById('preRenderContent');
        if (!el?.firstElementChild || measured === el.firstElementChild || !el.clientWidth) return;
        const name = normalize(el.querySelector('h1,h2,h3,h4,.chapterTitle')?.textContent);
        const columns = el.scrollWidth / el.clientWidth;
        if (!name || Math.abs(columns - Math.round(columns)) > 0.01 || columns < 1 || columns > 500) return;
        measured = el.firstElementChild;
        const total = Math.round(columns), width = el.clientWidth;
        const nodes = el.querySelectorAll('[data-wr-role="text"]');
        const pages = Array.from({ length: total }, () => ({ lines: [], count: 0 }));
        // 超长或特殊版式仅保留总页数，避免为进度信息阻塞正文排版。
        if (nodes.length <= 40000) {
            const origin = el.getBoundingClientRect();
            for (const span of nodes) {
                const rect = span.getBoundingClientRect();
                if (!rect.width || !rect.height) continue;
                const column = Math.floor((rect.left - origin.left + rect.width / 2) / width);
                const page = pages[column];
                if (!page) continue;
                const y = rect.top - origin.top + rect.height / 2;
                const right = rect.right - origin.left - column * width;
                const line = page.lines.at(-1);
                if (line && Math.abs(line.y - y) < rect.height * 0.6) line.right = Math.max(line.right, right);
                else page.lines.push({ y, right });
                page.count++;
            }
        }
        layouts.set(name, { pages, width });
        if (layouts.size > 6) layouts.delete(layouts.keys().next().value);
    }

    // 只读缩小后画布的透明度，取得每一行的纵向中心和右边界。跨域、纯图片、
    // 全宽连续行等无法可靠区分的页面，宁可省略页码。
    function visibleLines(canvas) {
        const sample = document.createElement('canvas');
        const w = sample.width = Math.ceil(canvas.clientWidth / 4);
        const h = sample.height = Math.ceil(canvas.clientHeight / 2);
        if (!w || !h) return [];
        const ctx = sample.getContext('2d');
        ctx.drawImage(canvas, 0, 0, w, h);
        const data = ctx.getImageData(0, 0, w, h).data;
        const lines = [];
        for (let y = 0; y < h; y++) {
            let x = w - 1;
            while (x >= 0 && data[(w * y + x) * 4 + 3] < 24) x--;
            if (x < 0) continue;
            const line = lines.at(-1);
            if (!line || y - line.bottom > 3) lines.push({ top: y, bottom: y, right: x * 4 });
            else {
                line.bottom = y;
                line.right = Math.max(line.right, x * 4);
            }
        }
        return lines;
    }

    function locate(canvas, layout) {
        if (!canvas || Math.abs(canvas.clientWidth - layout.width) > 1) return;
        let visible;
        try { visible = visibleLines(canvas); } catch { return; }
        if (!visible.length) return;
        let match;
        for (const [index, page] of layout.pages.entries()) {
            if (page.lines.length !== visible.length) continue;
            const aligned = page.lines.filter(({ y, right }, i) => {
                const row = visible[i];
                return Math.abs(y - row.top - row.bottom) < 8 && Math.abs(right - row.right) < 25;
            }).length;
            if (aligned < Math.ceil(visible.length * 0.9)) continue;
            if (match !== undefined) return; // 多页行形相同，不猜。
            match = index;
        }
        return match;
    }

    // 阅读器重排有时会回退一两页。记录原页首字的序号，仅在同一章、字数一致且
    // 新旧页都能唯一识别时纠正小幅偏差。任何手动操作均优先，不跨章、不盲目重试。
    let position, restoring, correction, correcting = false;
    function cancelCorrection() {
        clearTimeout(correction);
        restoring = null;
    }
    function trackPosition(name, layout, index, canRead) {
        const { pages } = layout;
        const count = pages.reduce((sum, page) => sum + page.count, 0);
        const offset = pages.slice(0, index).reduce((sum, page) => sum + page.count, 0);
        const path = location.pathname;
        const matches = pos => pos?.path === path && pos.name === name && pos.count === count;
        const onPage = pos => matches(pos) && pos.offset >= offset && pos.offset < offset + pages[index].count;
        if (!matches(restoring) || !canRead || !document.querySelector('.renderTarget_pager_content_single')) {
            cancelCorrection();
        }
        if (!restoring || onPage(restoring)) {
            if (restoring) position = restoring;
            else if (!onPage(position)) position = { name, path, offset, count };
            cancelCorrection();
            return;
        }
        const target = restoring;
        let end = 0;
        const goal = pages.findIndex(p => (end += p.count) > target.offset);
        if (goal < 0 || Math.abs(goal - index) > 3 || performance.now() > target.until) {
            cancelCorrection();
            position = { name, path, offset, count };
            return;
        }
        if (target.from === index) return;
        target.from = index;
        clearTimeout(correction);
        correction = setTimeout(() => {
            if (restoring !== target || document.hidden || location.pathname !== path || blocked() ||
                locate(document.querySelector('.wr_canvasContainer canvas'), layout) !== index) return;
            const selector = goal > index ? '.renderTarget_pager_button_right' :
                '.renderTarget_pager_button:not(.renderTarget_pager_button_right)';
            const button = document.querySelector(selector);
            if (!button?.getClientRects().length || button.disabled) return;
            correcting = true;
            try { button.click(); } finally { correcting = false; }
        }, 170);
    }

    new MutationObserver(measure).observe(document.documentElement, { childList: true, subtree: true });
    measure();
    // 同章翻页可能没有 DOM 变化。动画后再检查一次，连续操作合并。
    function afterTurn() {
        schedule();
        clearTimeout(refresh);
        refresh = setTimeout(schedule, 350);
    }
    window.addEventListener('resize', () => {
        if (position) restoring = { ...position, from: null, until: performance.now() + 2500 };
        clearTimeout(correction);
        layouts.clear();
        measured = null;
        afterTurn();
    });
    for (const type of ['pointerdown', 'wheel', 'touchstart', 'keydown', 'pagehide']) {
        document.addEventListener(type, cancelCorrection, true);
    }
    document.addEventListener('keydown', e => {
        if (['ArrowLeft', 'ArrowRight', 'PageDown', 'PageUp', ' '].includes(e.key)) afterTurn();
    }, true);
    document.addEventListener('click', e => {
        if (e.target.closest?.('.renderTarget_pager_button,.readerCatalog_list_item,.readerControls_item')) {
            if (!correcting) cancelCorrection();
            afterTurn();
        }
    }, true);

    return canRead => {
        const reader = document.querySelector('.wr_horizontalReader');
        const selected = document.querySelector('.readerCatalog_list_item_selected');
        if (!reader || selected?.classList.contains('readerCatalog_list_item_disabled')) return '';
        const name = normalize(selected?.querySelector('.readerCatalog_list_item_title_text')?.textContent);
        const layout = layouts.get(name);
        let total = layout?.pages.length, page, remaining;
        // 有直接页码时优先采用阅读器的计算结果。
        const vm = reader.__vue__;
        if (typeof vm?.getCurrentChapterPages === 'function') {
            const pages = vm.getCurrentChapterPages();
            const idx = pages?.findIndex(p => p.pageIdx === vm.leftPageChapterInfo?.pageIdx);
            if (idx >= 0 && Number.isInteger(pages[idx].pageIdx)) {
                total = pages.length;
                page = idx + 1;
                remaining = vm.currentChapter?.wordCount * (total - idx) / total;
            }
        }
        if (!total) return '';
        if (!page && layout) {
            const canvas = reader.querySelector('.wr_canvasContainer canvas');
            const index = locate(canvas, layout);
            if (index === undefined) return '本章共 ' + total + ' 页';
            trackPosition(name, layout, index, canRead);
            page = index + 1;
            remaining = layout.pages.slice(index).reduce((sum, p) => sum + p.count, 0);
        }
        const position = '本章 ' + page + ' / ' + total;
        if (page === total) return position + '  ·  本章末页';
        if (!remaining) return position;
        return position + '  ·  约剩 ' + Math.ceil(remaining / 400) + ' 分钟';
    };
})
