// 全书页码可用时返回 [书名, 章节, -1, 当前页, 总页数]，
// 否则第三项为微信读书提供的全书进度（0…1，未知为 -1）。
(() => {
    try {
        if (!location.pathname.startsWith('/web/reader/')) return ['', '', -1];
        const text = selector => document.querySelector(selector)?.textContent.trim() || '';
        const titleFromDocument = (document.title || '').replace(/\s*[-|]\s*微信读书.*$/, '').trim();
        const book = (text('.readerTopBar_title_link') || text('.readerCatalog_bookInfo_title_txt') || titleFromDocument)
            .replace(/\s+/g, ' ');
        const selected = '.readerCatalog_list_item_selected';
        const chapter = text(selected + ' .readerCatalog_list_item_title_text') ||
            text('.readerTopBar_title_chapter') || text('.readerChapterContent .chapterTitle');
        const titles = [book, chapter === book ? '' : chapter];

        // PDF 的输入框是从 1 开始的页码，旁边的总页数形如「of 320」。
        const input = document.querySelector('.reader_pdf_tool_content_navigator_input');
        const pdf = document.querySelector('.reader_pdfViewer')?.__vue__;
        if (pdf && Number.isSafeInteger(pdf.currentShowingPageIdx) && Number.isSafeInteger(pdf.pageCount)) {
            if (pdf.shouldShowLoading || pdf.shouldShowError) return [...titles, -1];
            return [...titles, -1, pdf.currentShowingPageIdx + 1, pdf.pageCount];
        }
        if (input) {
            // 用户输入的跳页目标在确认前不代表当前阅读位置。
            if (input === document.activeElement) return null;
            const total = text('.reader_pdf_tool_content_pageCount').match(/^(?:of|\/)\s*(\d+)$/i);
            if (!total || !/^\d+$/.test(input.value)) return [...titles, -1];
            return [...titles, -1, Number(input.value), Number(total[1])];
        }

        for (const selector of ['.renderTarget_pager', '.readerFooter_content', '.readerTopBar_pageInfo']) {
            const pages = text(selector).match(/^(?:上一页\s*)?(\d+)\s*\/\s*(\d+)(?:\s*下一页)?$/);
            if (pages) return [...titles, -1, Number(pages[1]), Number(pages[2])];
        }

        // 流式排版只加载相邻章节，已渲染页数不能当作全书总页数。
        const percent = text(selected + ' .readerCatalog_list_item_meta_progress')
            .match(/^(?:当前读到\s*)?(\d+(?:\.\d+)?)\s*%$/);
        return [...titles, percent && Number(percent[1]) <= 100 ? Number(percent[1]) / 100 : -1];
    } catch (e) {
        return ['', '', -1];
    }
})()
