try {
    const root = document.documentElement;
    const catalog = document.querySelector('.readerCatalog');
    const hide = () => {
        const current = document.querySelector('.readerCatalog');
        if (current) current.style.setProperty('display', 'none', 'important');
        const wasOpen = root.dataset.drawerCatalogOpen === 'true';
        delete root.dataset.drawerCatalogOpen;
        return wasOpen;
    };
    const notifyClosed = () => {
        try { window.webkit.messageHandlers.catalogClosed.postMessage(null); } catch (e) {}
    };
    if (!window.__weReadDrawerCatalogOutside) {
        window.__weReadDrawerCatalogOutside = true;
        document.addEventListener('click', event => {
            try {
                if (root.dataset.drawerCatalogOpen !== 'true') return;
                if (event.target instanceof Element && event.target.closest('.readerCatalog')) return;
                if (hide()) notifyClosed();
            } catch (e) {}
        }, true);
    }
    if (action === 'close') {
        hide();
        return false;
    }
    if (!catalog || !catalog.querySelector('.readerCatalog_list_item')) return null;
    if (!catalog.dataset.drawerCatalogBound) {
        catalog.addEventListener('click', event => {
            if (event.target.closest('.readerCatalog_list_item')) {
                hide();
                notifyClosed();
            }
        });
        catalog.dataset.drawerCatalogBound = 'true';
    }
    const isOpen = getComputedStyle(catalog).display !== 'none';
    if (isOpen) {
        hide();
        return false;
    }
    catalog.style.setProperty('display', 'flex', 'important');
    window.getSelection()?.removeAllRanges();
    root.dataset.drawerCatalogOpen = 'true';
    // 只滚动目录内部。正文和外层页面保持在原来的位置。
    const list = catalog.querySelector('.readerCatalog_list_scroll_area');
    const selected = catalog.querySelector('.readerCatalog_list_item_selected');
    if (list && selected) {
        const top = selected.getBoundingClientRect().top - list.getBoundingClientRect().top;
        list.scrollTop += top - Math.max(0, list.clientHeight - selected.offsetHeight) * 0.32;
    }
    return true;
} catch (e) {
    return null;
}
