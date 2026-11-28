// 读取当前书名、章节与全书进度（按目录章节序号估算），供抽屉顶栏显示。
// 返回 [书名, 章节, 进度(0~1，未知为 -1)]；元素缺失时安全降级。
(() => {
    try {
        const text = selector => {
            const el = document.querySelector(selector);
            return el ? (el.textContent || '').replace(/\s+/g, ' ').trim() : '';
        };
        if (!location.pathname.startsWith('/web/reader/')) return ['', '', -1];
        const titleFromDocument = (document.title || '').replace(/\s*[-|]\s*微信读书.*$/, '').trim();
        const book = text('.readerTopBar_title_link') || text('.readerCatalog_bookInfo_title_txt') || titleFromDocument;
        const items = Array.from(document.querySelectorAll('.readerCatalog_list_item'));
        const selectedIndex = items.findIndex(el => el.classList.contains('readerCatalog_list_item_selected'));
        const selected = selectedIndex >= 0 ? items[selectedIndex] : null;
        const chapter = (selected && selected.querySelector('.readerCatalog_list_item_title_text')?.textContent.trim()) ||
            text('.readerTopBar_title_chapter') || text('.readerChapterContent .chapterTitle');
        const progress = selectedIndex >= 0 && items.length > 0 ? (selectedIndex + 1) / items.length : -1;
        return [book, chapter === book ? '' : chapter, progress];
    } catch (e) {
        return ['', '', -1];
    }
})()
